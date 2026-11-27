import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import '../models/barber_appointment.dart';
import '../models/barber_professional.dart';
import '../models/barber_service.dart';

/// Modelo de bloqueio de horário salvo em `barber_blocked_slots`.
class BarberBlockedSlot {
  const BarberBlockedSlot({
    required this.id,
    required this.date,
    required this.timeSlot,
    required this.durationMinutes,
    required this.reason,
    this.professionalId,
    this.createdAt,
  });

  final String id;
  final String date;
  final String timeSlot;
  final int durationMinutes;
  final String reason;
  final String? professionalId;
  final DateTime? createdAt;

  String get formattedDateDisplay {
    final parts = date.split('-');
    if (parts.length == 3) {
      return '${parts[2]}/${parts[1]}/${parts[0]}';
    }
    return date;
  }

  factory BarberBlockedSlot.fromMap(Map<String, dynamic> map, String docId) {
    return BarberBlockedSlot(
      id: docId,
      date: map['date'] as String? ?? '',
      timeSlot: map['timeSlot'] as String? ?? '',
      durationMinutes: (map['durationMinutes'] as num?)?.toInt() ?? 30,
      reason: map['reason'] as String? ?? '',
      professionalId: map['professionalId'] as String?,
      createdAt: map['createdAt'] is String
          ? DateTime.tryParse(map['createdAt'] as String)
          : null,
    );
  }
}

/// Modelo de funcionário da barbearia salvo em `barber_employees/{uid}`.
class BarberEmployeeRecord {
  const BarberEmployeeRecord({
    required this.uid,
    required this.name,
    required this.email,
    required this.status,
    required this.permissions,
    this.phone,
    this.updatedAt,
  });

  final String uid;
  final String name;
  final String email;
  final String status; // 'active' | 'revoked'
  final List<String> permissions;
  final String? phone;
  final String? updatedAt;

  bool get isActive => status == 'active';

  factory BarberEmployeeRecord.fromMap(Map<String, dynamic> map) {
    final rawPerms = map['permissions'];
    final perms = rawPerms is List
        ? rawPerms.map((e) => e.toString()).toList()
        : <String>[];
    return BarberEmployeeRecord(
      uid: map['uid'] as String? ?? '',
      name: map['name'] as String? ?? '',
      email: map['email'] as String? ?? '',
      status: map['status'] as String? ?? 'active',
      permissions: perms,
      phone: map['phone'] as String?,
      updatedAt: map['updatedAt'] as String?,
    );
  }
}

/// Resultado de exclusão/desativação segura de serviço ou profissional.
class SafeCatalogDeleteResult {
  const SafeCatalogDeleteResult({
    required this.deletedPermanently,
    required this.deactivatedInstead,
    required this.message,
  });

  final bool deletedPermanently;
  final bool deactivatedInstead;
  final String message;
}

/// Métricas consolidadas do painel administrativo extraídas do Firestore.
class BarberDashboardMetrics {
  const BarberDashboardMetrics({
    required this.totalAppointments,
    required this.totalRevenue,
    this.confirmedOrCompletedCount = 0,
    this.pendingCount = 0,
  });

  final int totalAppointments;
  final double totalRevenue;
  final int confirmedOrCompletedCount;
  final int pendingCount;

  static const empty = BarberDashboardMetrics(
    totalAppointments: 0,
    totalRevenue: 0.0,
  );
}

/// Serviço administrativo para gerenciar agenda, serviços, profissionais,
/// bloqueios, funcionários e auditoria da barbearia.
class BarbershopAdminService {
  BarbershopAdminService({
    FirebaseFirestore? firestore,
    FirebaseFunctions? functions,
    FirebaseAuth? auth,
  })  : _firestoreInstance = firestore,
        _functionsInstance = functions,
        _authInstance = auth;

  final FirebaseFirestore? _firestoreInstance;
  final FirebaseFunctions? _functionsInstance;
  final FirebaseAuth? _authInstance;

  FirebaseFirestore get _firestore =>
      _firestoreInstance ?? FirebaseFirestore.instance;

  FirebaseFunctions get _functions =>
      _functionsInstance ??
      FirebaseFunctions.instanceFor(region: 'southamerica-east1');

  FirebaseAuth get _auth => _authInstance ?? FirebaseAuth.instance;

  CollectionReference<Map<String, dynamic>> get _appointmentsCollection =>
      _firestore.collection('barber_appointments');

  CollectionReference<Map<String, dynamic>> get _servicesCollection =>
      _firestore.collection('barber_services');

  CollectionReference<Map<String, dynamic>> get _professionalsCollection =>
      _firestore.collection('barber_professionals');

  CollectionReference<Map<String, dynamic>> get _blockedSlotsCollection =>
      _firestore.collection('barber_blocked_slots');

  CollectionReference<Map<String, dynamic>> get _auditLogsCollection =>
      _firestore.collection('barber_audit_logs');

  static final RegExp _datePattern = RegExp(r'^\d{4}-\d{2}-\d{2}$');
  static final RegExp _timePattern = RegExp(r'^\d{2}:\d{2}$');

  Future<void> _recordAuditLog({
    required String action,
    required String targetId,
    String targetType = 'barber_catalog',
    Map<String, dynamic>? details,
  }) async {
    try {
      final user = _auth.currentUser;
      await _auditLogsCollection.add({
        'action': action,
        'targetType': targetType,
        'actorUid': user?.uid ?? 'admin',
        'actorEmail': user?.email ?? '',
        'targetId': targetId,
        if (details != null) 'details': details,
        'createdAt': DateTime.now().toIso8601String(),
      });
    } catch (e) {
      debugPrint(
          '[BarbershopAdminService] Falha ao gravar log de auditoria: $e');
    }
  }

  /// Valida os campos de [BarberService] de acordo com `validBarberService` em `firestore.rules`.
  static Map<String, dynamic> buildValidatedServiceMap(BarberService service) {
    final id = service.id.trim();
    final name = service.name.trim();
    if (id.isEmpty) {
      throw ArgumentError('O identificador do serviço é obrigatório.');
    }
    if (name.isEmpty || name.length > 120) {
      throw ArgumentError(
        'O nome do serviço deve ter entre 1 e 120 caracteres.',
      );
    }
    if (!service.price.isFinite ||
        service.price <= 0 ||
        service.price > 10000) {
      throw ArgumentError(
        'O preço do serviço deve ser maior que zero e até R\$ 10.000,00.',
      );
    }
    if (service.durationMinutes < 5 || service.durationMinutes > 480) {
      throw ArgumentError(
        'A duração do serviço deve estar entre 5 e 480 minutos.',
      );
    }

    // Garante gravação como `number` (double) no Firestore, arredondado a centavos.
    final double normalizedPrice = (service.price * 100).roundToDouble() / 100;

    return <String, dynamic>{
      'id': id,
      'name': name,
      'description': service.description.trim(),
      'price': normalizedPrice,
      'durationMinutes': service.durationMinutes,
      'category':
          service.category.trim().isEmpty ? 'Cabelo' : service.category.trim(),
      'imageUrl': service.imageUrl,
      'isActive': service.isActive,
    };
  }

  /// Valida os campos de [BarberProfessional] de acordo com `validBarberProfessional` em `firestore.rules`.
  static Map<String, dynamic> buildValidatedProfessionalMap(
    BarberProfessional professional,
  ) {
    final id = professional.id.trim();
    final name = professional.name.trim();
    if (id.isEmpty) {
      throw ArgumentError('O identificador do profissional é obrigatório.');
    }
    if (name.isEmpty || name.length > 120) {
      throw ArgumentError(
        'O nome do profissional deve ter entre 1 e 120 caracteres.',
      );
    }
    if (!_timePattern.hasMatch(professional.workStartHour) ||
        !_timePattern.hasMatch(professional.workEndHour)) {
      throw ArgumentError(
        'Os horários de expediente devem estar no formato HH:mm.',
      );
    }
    if (professional.workDays.isEmpty ||
        professional.workDays.any((d) => d < 1 || d > 7)) {
      throw ArgumentError(
        'Selecione pelo menos um dia de trabalho válido (Segunda a Domingo).',
      );
    }

    final sortedDays = [...professional.workDays.toSet()]..sort();

    return <String, dynamic>{
      'id': id,
      'name': name,
      'nickname': professional.nickname?.trim(),
      'photoUrl': professional.photoUrl,
      'phone': professional.phone?.trim(),
      'bio': professional.bio?.trim(),
      'specialties': professional.specialties,
      'isActive': professional.isActive,
      'workDays': sortedDays,
      'workStartHour': professional.workStartHour,
      'workEndHour': professional.workEndHour,
      'lunchStartHour': professional.lunchStartHour,
      'lunchEndHour': professional.lunchEndHour,
    };
  }

  /// Valida e monta o payload de bloqueio de horário conforme `validBlockedSlot` em `firestore.rules`.
  static Map<String, dynamic> buildValidatedBlockedSlotMap({
    required String date,
    required String timeSlot,
    required String reason,
    int durationMinutes = 30,
    String? professionalId,
  }) {
    final cleanDate = date.trim();
    final cleanTime = timeSlot.trim();
    final cleanReason = reason.trim();

    if (!_datePattern.hasMatch(cleanDate)) {
      throw ArgumentError(
        'A data do bloqueio deve estar no formato AAAA-MM-DD.',
      );
    }
    if (!_timePattern.hasMatch(cleanTime)) {
      throw ArgumentError('O horário do bloqueio deve estar no formato HH:mm.');
    }
    if (durationMinutes <= 0 || durationMinutes > 720) {
      throw ArgumentError(
        'A duração do bloqueio deve ser maior que zero (1 a 720 minutos).',
      );
    }
    if (cleanReason.length > 200) {
      throw ArgumentError(
        'O motivo do bloqueio deve ter no máximo 200 caracteres.',
      );
    }

    return <String, dynamic>{
      'date': cleanDate,
      'timeSlot': cleanTime,
      'durationMinutes': durationMinutes,
      'reason': cleanReason,
      if (professionalId != null && professionalId.trim().isNotEmpty)
        'professionalId': professionalId.trim(),
      'createdAt': DateTime.now().toIso8601String(),
    };
  }

  /// Consulta todos os serviços reais cadastrados no Firestore (ativos e inativos para o admin).
  Future<List<BarberService>> getAllServices() async {
    final snapshot = await _servicesCollection.get();
    final list = snapshot.docs
        .map((doc) => BarberService.fromMap(doc.data(), doc.id))
        .toList();
    list.sort((a, b) => a.name.compareTo(b.name));
    return list;
  }

  /// Consulta todos os profissionais reais cadastrados no Firestore (ativos e inativos para o admin).
  Future<List<BarberProfessional>> getAllProfessionals() async {
    final snapshot = await _professionalsCollection.get();
    final list = snapshot.docs
        .map((doc) => BarberProfessional.fromMap(doc.data(), doc.id))
        .toList();
    list.sort((a, b) => a.name.compareTo(b.name));
    return list;
  }

  /// Consulta agendamentos por data específica (AAAA-MM-DD) e opcionalmente por profissional.
  Future<List<BarberAppointment>> getAppointmentsByDate(
    String dateString, {
    String? professionalId,
  }) async {
    final snapshot = await _appointmentsCollection
        .where('date', isEqualTo: dateString)
        .get();

    var list = snapshot.docs
        .map((doc) => BarberAppointment.fromMap(doc.data(), doc.id))
        .toList();

    if (professionalId != null &&
        professionalId.isNotEmpty &&
        professionalId != 'all') {
      list = list.where((a) => a.professionalId == professionalId).toList();
    }

    list.sort((a, b) => a.timeSlot.compareTo(b.timeSlot));
    return list;
  }

  /// Consulta todos os agendamentos recentes.
  Future<List<BarberAppointment>> getAllAppointments({int limit = 50}) async {
    final snapshot = await _appointmentsCollection.limit(limit).get();

    final list = snapshot.docs
        .map((doc) => BarberAppointment.fromMap(doc.data(), doc.id))
        .toList();

    list.sort((a, b) {
      final dateComp = b.date.compareTo(a.date);
      if (dateComp != 0) return dateComp;
      return a.timeSlot.compareTo(b.timeSlot);
    });
    return list;
  }

  /// Calcula as métricas reais consolidadas a partir dos documentos em `barber_appointments`.
  Future<BarberDashboardMetrics> getDashboardMetrics() async {
    final snapshot = await _appointmentsCollection.get();
    final appointments = snapshot.docs
        .map((doc) => BarberAppointment.fromMap(doc.data(), doc.id))
        .where((appt) => !appt.isCanceled)
        .toList();

    final totalAppointments = appointments.length;
    final totalRevenue = appointments.fold<double>(
      0.0,
      // ignore: avoid_types_as_parameter_names
      (sum, appt) => sum + appt.servicePrice,
    );
    final confirmedOrCompletedCount = appointments
        .where((appt) => appt.isConfirmed || appt.isCompleted)
        .length;
    final pendingCount =
        appointments.where((appt) => appt.isPendingPayment).length;

    return BarberDashboardMetrics(
      totalAppointments: totalAppointments,
      totalRevenue: (totalRevenue * 100).roundToDouble() / 100,
      confirmedOrCompletedCount: confirmedOrCompletedCount,
      pendingCount: pendingCount,
    );
  }

  /// Atualiza o status do agendamento e registra histórico e auditoria.
  Future<void> updateAppointmentStatus({
    required String appointmentId,
    required String newStatus,
    String? paymentStatus,
    String? remainingPaymentStatus,
    String? note,
  }) async {
    final nowIso = DateTime.now().toIso8601String();
    final user = _auth.currentUser;
    final historyEntry = <String, dynamic>{
      'action': 'status_updated:$newStatus',
      'at': nowIso,
      'by': user?.email ?? user?.uid ?? 'admin',
      if (paymentStatus != null) 'paymentStatus': paymentStatus,
      if (remainingPaymentStatus != null)
        'remainingPaymentStatus': remainingPaymentStatus,
      if (note != null && note.trim().isNotEmpty) 'note': note.trim(),
    };

    final updates = <String, dynamic>{
      'status': newStatus,
      'updatedAt': nowIso,
      'history': FieldValue.arrayUnion([historyEntry]),
    };
    if (paymentStatus != null) {
      updates['paymentStatus'] = paymentStatus;
    }
    if (remainingPaymentStatus != null) {
      updates['remainingPaymentStatus'] = remainingPaymentStatus;
    }

    await _appointmentsCollection.doc(appointmentId).update(updates);
    await _recordAuditLog(
      action: 'update_appointment_status',
      targetId: appointmentId,
      details: {
        'newStatus': newStatus,
        if (paymentStatus != null) 'paymentStatus': paymentStatus,
        if (remainingPaymentStatus != null)
          'remainingPaymentStatus': remainingPaymentStatus,
      },
    );
  }

  /// Cancela um agendamento via Cloud Function transacional `cancelBarbershopBooking`.
  Future<void> cancelAppointmentAdmin({
    required String appointmentId,
    String? reason,
  }) async {
    final callable = _functions.httpsCallable('cancelBarbershopBooking');
    await callable.call<Map<String, dynamic>>({
      'appointmentId': appointmentId.trim(),
      if (reason != null && reason.trim().isNotEmpty) 'reason': reason.trim(),
    });
  }

  /// Remarca um agendamento via Cloud Function transacional `rescheduleBarbershopBooking`.
  Future<Map<String, dynamic>> rescheduleAppointmentAdmin({
    required String appointmentId,
    required String newDate,
    required String newTimeSlot,
    String? newProfessionalId,
    String? reason,
  }) async {
    final callable = _functions.httpsCallable('rescheduleBarbershopBooking');
    final response = await callable.call<Map<String, dynamic>>({
      'appointmentId': appointmentId.trim(),
      'newDate': newDate.trim(),
      'newTimeSlot': newTimeSlot.trim(),
      if (newProfessionalId != null && newProfessionalId.trim().isNotEmpty)
        'newProfessionalId': newProfessionalId.trim(),
      if (reason != null && reason.trim().isNotEmpty) 'reason': reason.trim(),
    });
    return Map<String, dynamic>.from(response.data);
  }

  /// Salva ou atualiza um serviço da barbearia com validação prévia compatível com Firestore Rules.
  Future<void> saveService(BarberService service) async {
    final id = service.id.trim().isEmpty
        ? _servicesCollection.doc().id
        : service.id.trim();
    final map = buildValidatedServiceMap(service);
    await _servicesCollection.doc(id).set(map, SetOptions(merge: true));
    await _recordAuditLog(
      action: 'save_service',
      targetId: id,
      details: {
        'name': service.name,
        'price': service.price,
        'isActive': service.isActive
      },
    );
  }

  /// Ativa ou desativa um serviço existente preservando seus campos obrigatórios.
  Future<void> setServiceActive(BarberService service, bool isActive) async {
    final updated = BarberService(
      id: service.id,
      name: service.name,
      description: service.description,
      price: service.price,
      durationMinutes: service.durationMinutes,
      category: service.category,
      imageUrl: service.imageUrl,
      isActive: isActive,
    );
    await saveService(updated);
  }

  /// Exclui um serviço permanentemente somente se não possuir agendamentos vinculados;
  /// caso possua histórico de agendamentos, desativa (`isActive: false`) para preservar integridade.
  Future<SafeCatalogDeleteResult> deleteOrDeactivateService(
    BarberService service,
  ) async {
    final linkedSnap = await _appointmentsCollection
        .where('serviceId', isEqualTo: service.id)
        .limit(1)
        .get();

    if (linkedSnap.docs.isNotEmpty) {
      await setServiceActive(service, false);
      await _recordAuditLog(
        action: 'deactivate_service_with_history',
        targetId: service.id,
        details: {'name': service.name},
      );
      return const SafeCatalogDeleteResult(
        deletedPermanently: false,
        deactivatedInstead: true,
        message:
            'Este serviço já possui agendamentos no histórico. Para preservar a integridade dos registros, ele foi DESATIVADO em vez de excluído.',
      );
    }

    await _servicesCollection.doc(service.id).delete();
    await _recordAuditLog(
      action: 'delete_service',
      targetId: service.id,
      details: {'name': service.name},
    );
    return const SafeCatalogDeleteResult(
      deletedPermanently: true,
      deactivatedInstead: false,
      message: 'Serviço excluído com sucesso.',
    );
  }

  /// Exclui um serviço diretamente por ID.
  Future<void> deleteService(String serviceId) async {
    await _servicesCollection.doc(serviceId).delete();
  }

  /// Salva ou atualiza um profissional da barbearia com validação prévia compatível com Firestore Rules.
  Future<void> saveProfessional(BarberProfessional professional) async {
    final id = professional.id.trim().isEmpty
        ? _professionalsCollection.doc().id
        : professional.id.trim();
    final map = buildValidatedProfessionalMap(professional);
    await _professionalsCollection.doc(id).set(map, SetOptions(merge: true));
    await _recordAuditLog(
      action: 'save_professional',
      targetId: id,
      details: {
        'name': professional.name,
        'isActive': professional.isActive,
        'workDays': professional.workDays,
      },
    );
  }

  /// Ativa ou desativa um profissional existente.
  Future<void> setProfessionalActive(
    BarberProfessional professional,
    bool isActive,
  ) async {
    final updated = BarberProfessional(
      id: professional.id,
      name: professional.name,
      nickname: professional.nickname,
      photoUrl: professional.photoUrl,
      phone: professional.phone,
      bio: professional.bio,
      specialties: professional.specialties,
      isActive: isActive,
      workDays: professional.workDays,
      workStartHour: professional.workStartHour,
      workEndHour: professional.workEndHour,
      lunchStartHour: professional.lunchStartHour,
      lunchEndHour: professional.lunchEndHour,
    );
    await saveProfessional(updated);
  }

  /// Exclui um profissional permanentemente somente se não possuir agendamentos vinculados;
  /// caso possua histórico, desativa (`isActive: false`) para preservar integridade.
  Future<SafeCatalogDeleteResult> deleteOrDeactivateProfessional(
    BarberProfessional professional,
  ) async {
    final linkedSnap = await _appointmentsCollection
        .where('professionalId', isEqualTo: professional.id)
        .limit(1)
        .get();

    if (linkedSnap.docs.isNotEmpty) {
      await setProfessionalActive(professional, false);
      await _recordAuditLog(
        action: 'deactivate_professional_with_history',
        targetId: professional.id,
        details: {'name': professional.name},
      );
      return const SafeCatalogDeleteResult(
        deletedPermanently: false,
        deactivatedInstead: true,
        message:
            'Este profissional já possui agendamentos vinculados no histórico. Para preservar os registros, ele foi DESATIVADO em vez de excluído.',
      );
    }

    await _professionalsCollection.doc(professional.id).delete();
    await _recordAuditLog(
      action: 'delete_professional',
      targetId: professional.id,
      details: {'name': professional.name},
    );
    return const SafeCatalogDeleteResult(
      deletedPermanently: true,
      deactivatedInstead: false,
      message: 'Profissional excluído com sucesso.',
    );
  }

  /// Lista os bloqueios de horário cadastrados em `barber_blocked_slots`.
  Future<List<BarberBlockedSlot>> getBlockedSlots({String? date}) async {
    Query<Map<String, dynamic>> query = _blockedSlotsCollection;
    if (date != null && date.trim().isNotEmpty) {
      query = query.where('date', isEqualTo: date.trim());
    }
    final snapshot = await query.get();
    final list = snapshot.docs
        .map((doc) => BarberBlockedSlot.fromMap(doc.data(), doc.id))
        .toList();
    list.sort((a, b) {
      final d = b.date.compareTo(a.date);
      if (d != 0) return d;
      return a.timeSlot.compareTo(b.timeSlot);
    });
    return list;
  }

  /// Remove (desbloqueia) um horário bloqueado em `barber_blocked_slots`.
  Future<void> deleteBlockedSlot(String slotId) async {
    await _blockedSlotsCollection.doc(slotId).delete();
    await _recordAuditLog(
      action: 'delete_blocked_slot',
      targetId: slotId,
    );
  }

  /// Bloqueia um horário específico na agenda enviando todos os campos obrigatórios (`durationMinutes`).
  Future<void> blockTimeSlot({
    required String date,
    required String timeSlot,
    required String reason,
    int durationMinutes = 30,
    String? professionalId,
  }) async {
    final payload = buildValidatedBlockedSlotMap(
      date: date,
      timeSlot: timeSlot,
      reason: reason,
      durationMinutes: durationMinutes,
      professionalId: professionalId,
    );
    final docRef = await _blockedSlotsCollection.add(payload);
    await _recordAuditLog(
      action: 'create_blocked_slot',
      targetId: docRef.id,
      details: payload,
    );
  }

  /// Lista funcionários cadastrados na barbearia via Cloud Function `listBarbershopEmployees`.
  Future<List<BarberEmployeeRecord>> listEmployees() async {
    final callable = _functions.httpsCallable('listBarbershopEmployees');
    final response = await callable.call<Map<String, dynamic>>({});
    final data = Map<String, dynamic>.from(response.data);
    final rawList = data['employees'];
    if (rawList is! List) return [];
    return rawList
        .whereType<Map>()
        .map((m) => BarberEmployeeRecord.fromMap(Map<String, dynamic>.from(m)))
        .toList();
  }

  /// Cadastra ou atualiza permissões de um funcionário da barbearia via Cloud Function `saveBarbershopEmployee`.
  Future<BarberEmployeeRecord> saveEmployee({
    required String email,
    required String name,
    required List<String> permissions,
    String? password,
    String? phone,
  }) async {
    final callable = _functions.httpsCallable('saveBarbershopEmployee');
    final response = await callable.call<Map<String, dynamic>>({
      'email': email.trim(),
      'name': name.trim(),
      'permissions': permissions,
      if (password != null && password.isNotEmpty) 'password': password,
      if (phone != null && phone.trim().isNotEmpty) 'phone': phone.trim(),
    });
    final data = Map<String, dynamic>.from(response.data);
    final empMap = Map<String, dynamic>.from(
      (data['employee'] as Map?) ?? <String, dynamic>{},
    );
    return BarberEmployeeRecord.fromMap(empMap);
  }

  /// Revoga imediatamente o acesso de um funcionário via Cloud Function `revokeBarbershopEmployee`.
  Future<void> revokeEmployee(String employeeUid) async {
    final callable = _functions.httpsCallable('revokeBarbershopEmployee');
    await callable.call<Map<String, dynamic>>({
      'employeeUid': employeeUid.trim(),
    });
  }

  /// Consulta os registros recentes de auditoria (`barber_audit_logs`).
  Future<List<Map<String, dynamic>>> getAuditLogs({int limit = 40}) async {
    final snapshot = await _auditLogsCollection.limit(limit).get();
    final list = snapshot.docs.map((doc) {
      final data = Map<String, dynamic>.from(doc.data());
      data['id'] = doc.id;
      return data;
    }).toList();
    list.sort((a, b) {
      final aDate = (a['createdAt'] as String?) ?? '';
      final bDate = (b['createdAt'] as String?) ?? '';
      return bDate.compareTo(aDate);
    });
    return list;
  }
}
