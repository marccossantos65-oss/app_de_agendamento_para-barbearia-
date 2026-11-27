import 'dart:async';

import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_app_check/firebase_app_check.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vaquinha_bet/core/app_check_config.dart';
import 'package:vaquinha_bet/models/barber_appointment.dart';
import 'package:vaquinha_bet/models/barber_professional.dart';
import 'package:vaquinha_bet/models/barber_service.dart';
import 'package:vaquinha_bet/models/store_access.dart';
import 'package:vaquinha_bet/screens/admin/barbershop_admin_dashboard_screen.dart';
import 'package:vaquinha_bet/screens/booking_payment_screen.dart';
import 'package:vaquinha_bet/services/barber_booking_service.dart';
import 'package:vaquinha_bet/services/barbershop_admin_service.dart';

class _FakeBarbershopAdminService extends BarbershopAdminService {
  @override
  Future<List<BarberAppointment>> getAppointmentsByDate(
    String dateString, {
    String? professionalId,
  }) async {
    return [
      BarberAppointment(
        id: 'appt_demo_1',
        serviceId: 'corte-tradicional',
        serviceName: 'Corte Tradicional',
        servicePrice: 45.0,
        depositAmount: 13.5,
        remainingAmount: 31.5,
        durationMinutes: 30,
        professionalId: 'barbeiro-mestre',
        professionalName: 'Lucas Ferreira',
        clientName: 'Cliente Real',
        clientPhone: '11999998888',
        date: dateString,
        timeSlot: '14:00',
        status: 'confirmed',
        paymentStatus: 'paid',
        createdAt: DateTime(2026, 11, 16, 10, 0),
      ),
    ];
  }

  @override
  Future<List<BarberService>> getAllServices() async {
    return const [
      BarberService(
        id: 'corte-tradicional',
        name: 'Corte Tradicional',
        description: 'Corte social e acabamento na navalha.',
        price: 45.0,
        durationMinutes: 30,
        isActive: true,
      ),
    ];
  }

  @override
  Future<List<BarberProfessional>> getAllProfessionals() async {
    return const [
      BarberProfessional(
        id: 'barbeiro-mestre',
        name: 'Lucas Ferreira',
        specialties: ['Mestre Barbeiro'],
        workStartHour: '09:00',
        workEndHour: '19:00',
        workDays: [1, 2, 3, 4, 5, 6],
        isActive: true,
      ),
    ];
  }

  @override
  Future<List<BarberBlockedSlot>> getBlockedSlots({String? date}) async {
    return const [
      BarberBlockedSlot(
        id: 'block_1',
        date: '2026-11-16',
        timeSlot: '12:00',
        durationMinutes: 60,
        reason: 'Almoço',
        professionalId: 'barbeiro-mestre',
      ),
    ];
  }

  @override
  Future<List<BarberEmployeeRecord>> listEmployees() async {
    return const [
      BarberEmployeeRecord(
        uid: 'emp_1',
        name: 'Atendente João',
        email: 'joao@barbearia.com',
        status: 'active',
        permissions: ['viewAppointments'],
      ),
    ];
  }

  @override
  Future<List<Map<String, dynamic>>> getAuditLogs({int limit = 40}) async {
    return [
      {
        'id': 'log_1',
        'action': 'save_service',
        'targetType': 'barber_catalog',
        'targetId': 'corte-tradicional',
        'actorEmail': 'owner@barbearia.com',
        'createdAt': '2026-11-16T12:00:00.000Z',
      },
    ];
  }
}

void main() {
  const sampleService = BarberService(
    id: 'corte-tradicional',
    name: 'Corte Tradicional',
    description: 'Corte social e acabamento na navalha.',
    price: 45.0,
    durationMinutes: 30,
    isActive: true,
  );

  const sampleProfessional = BarberProfessional(
    id: 'barbeiro-mestre',
    name: 'Lucas Ferreira',
    specialties: ['Mestre Barbeiro'],
    workStartHour: '09:00',
    workEndHour: '19:00',
    workDays: [1, 2, 3, 4, 5, 6],
    isActive: true,
  );

  final sampleDate = DateTime(2026, 11, 16);

  group('1. AppCheckConfig — Configuração Web sem chaves falsas', () {
    test('retorna null quando nenhuma site key é fornecida e rejeita placeholders ou chave de teste v2', () {
      expect(
        AppCheckConfig.resolveWebProvider(siteKey: ''),
        isNull,
      );
      expect(
        AppCheckConfig.resolveWebProvider(
          siteKey: 'RECAPTCHA_ENTERPRISE_SITE_KEY',
        ),
        isNull,
      );
      expect(
        AppCheckConfig.resolveWebProvider(
          siteKey: '6LeIxAcTAAAAAJcZVRqyHh71UMIEGNQ_MXjiZKhI',
        ),
        isNull,
      );
    });

    test('retorna ReCaptchaEnterpriseProvider ou ReCaptchaV3Provider quando site key real é configurada', () {
      final enterprise = AppCheckConfig.resolveWebProvider(
        siteKey: '6LcRealEnterpriseSiteKeyExample123456',
        providerType: 'enterprise',
      );
      expect(enterprise, isA<ReCaptchaEnterpriseProvider>());

      final v3 = AppCheckConfig.resolveWebProvider(
        siteKey: '6LcRealV3SiteKeyExample123456',
        providerType: 'v3',
      );
      expect(v3, isA<ReCaptchaV3Provider>());
    });
  });

  group('2 & 9. BarberBookingService.getAvailableTimeSlots — Sem fallback silencioso', () {
    test('retorna horários reais vindos da Cloud Function getBarbershopAvailableSlots', () async {
      final service = BarberBookingService(
        callableInvoker: (functionName, payload) async {
          expect(functionName, 'getBarbershopAvailableSlots');
          expect(payload['date'], '2026-11-16');
          expect(payload['professionalId'], 'barbeiro-mestre');
          expect(payload['serviceId'], 'corte-tradicional');
          return <String, dynamic>{
            'availableSlots': ['09:00', '09:30', '10:00', '14:00'],
          };
        },
      );

      final slots = await service.getAvailableTimeSlots(
        date: sampleDate,
        service: sampleService,
        professional: sampleProfessional,
      );

      expect(slots, equals(['09:00', '09:30', '10:00', '14:00']));
    });

    test('falha do App Check (unauthenticated) lança BarberBackendException e NÃO calcula horários localmente', () async {
      final service = BarberBookingService(
        callableInvoker: (functionName, payload) async {
          throw FirebaseFunctionsException(
            code: 'unauthenticated',
            message: 'Unauthenticated',
          );
        },
      );

      await expectLater(
        () => service.getAvailableTimeSlots(
          date: sampleDate,
          service: sampleService,
          professional: sampleProfessional,
        ),
        throwsA(
          isA<BarberBackendException>()
              .having((e) => e.code, 'code', 'unauthenticated')
              .having(
                (e) => e.message,
                'message',
                contains('App Check'),
              ),
        ),
      );
    });

    test('erro de conexão/timeout apresenta mensagem clara em vez de lista fictícia', () async {
      final service = BarberBookingService(
        callableInvoker: (functionName, payload) async {
          throw TimeoutException('Tempo limite esgotado');
        },
      );

      await expectLater(
        () => service.getAvailableTimeSlots(
          date: sampleDate,
          service: sampleService,
          professional: sampleProfessional,
        ),
        throwsA(
          isA<BarberBackendException>()
              .having((e) => e.code, 'code', 'deadline-exceeded')
              .having(
                (e) => e.message,
                'message',
                contains('Tempo limite esgotado'),
              ),
        ),
      );
    });
  });

  group('3, 4 & 5. BarberBookingService.createAppointment — Eliminação de reservas fictícias (dev_app_*)', () {
    test('falha do App Check não cria reserva e lança BarberBackendException', () async {
      final service = BarberBookingService(
        callableInvoker: (functionName, payload) async {
          throw FirebaseFunctionsException(
            code: 'unauthenticated',
            message: 'Unauthenticated App Check token',
          );
        },
      );

      await expectLater(
        () => service.createAppointment(
          service: sampleService,
          professional: sampleProfessional,
          clientName: 'Carlos Teste',
          clientPhone: '11999998888',
          date: sampleDate,
          timeSlot: '10:00',
        ),
        throwsA(
          isA<BarberBackendException>()
              .having((e) => e.code, 'code', 'unauthenticated')
              .having((e) => e.message, 'message', contains('App Check')),
        ),
      );
    });

    test('falha da Cloud Function (internal / unavailable / already-exists) nunca gera dev_app_*', () async {
      final service = BarberBookingService(
        callableInvoker: (functionName, payload) async {
          throw FirebaseFunctionsException(
            code: 'unavailable',
            message: 'Functions emulator offline',
          );
        },
      );

      BarberBackendException? caughtError;
      try {
        await service.createAppointment(
          service: sampleService,
          professional: sampleProfessional,
          clientName: 'Carlos Teste',
          clientPhone: '11999998888',
          date: sampleDate,
          timeSlot: '10:00',
        );
      } on BarberBackendException catch (e) {
        caughtError = e;
      }

      expect(caughtError, isNotNull);
      expect(caughtError!.code, 'unavailable');
    });

    test('rejeita resposta do backend sem appointmentId válido ou com prefixo dev_app_', () async {
      final serviceWithFakeId = BarberBookingService(
        callableInvoker: (functionName, payload) async {
          return <String, dynamic>{
            'appointmentId': 'dev_app_123456',
            'status': 'pending_payment',
          };
        },
      );

      await expectLater(
        () => serviceWithFakeId.createAppointment(
          service: sampleService,
          professional: sampleProfessional,
          clientName: 'Carlos Teste',
          clientPhone: '11999998888',
          date: sampleDate,
          timeSlot: '10:00',
        ),
        throwsA(
          isA<BarberBackendException>().having(
            (e) => e.message,
            'message',
            contains('confirmação válida'),
          ),
        ),
      );
    });

    test('reserva válida só é retornada após confirmação real do backend com appointmentId real', () async {
      final service = BarberBookingService(
        callableInvoker: (functionName, payload) async {
          expect(functionName, 'createBarbershopBooking');
          return <String, dynamic>{
            'appointmentId': 'appt_real_987654',
            'status': 'pending_payment',
            'paymentStatus': 'pending',
            'servicePrice': 45.0,
            'depositAmount': 13.5,
            'remainingAmount': 31.5,
            'durationMinutes': 30,
            'pixQrCode': '00020126580014br.gov.bcb.pix...',
          };
        },
      );

      final appt = await service.createAppointment(
        service: sampleService,
        professional: sampleProfessional,
        clientName: 'Carlos Teste',
        clientPhone: '11999998888',
        date: sampleDate,
        timeSlot: '10:00',
      );

      expect(appt.id, 'appt_real_987654');
      expect(appt.id.startsWith('dev_app_'), isFalse);
      expect(appt.status, 'pending_payment');
      expect(appt.servicePrice, 45.0);
      expect(appt.depositAmount, 13.5);
      expect(appt.remainingAmount, 31.5);
    });
  });

  group('8. BarbershopAdminService — Validação de bloqueio de horário e catálogo', () {
    test('buildValidatedBlockedSlotMap grava todos os campos obrigatórios (date, timeSlot, durationMinutes, reason)', () {
      final data = BarbershopAdminService.buildValidatedBlockedSlotMap(
        date: '2026-11-16',
        timeSlot: '12:00',
        durationMinutes: 60,
        reason: 'Almoço / Intervalo',
        professionalId: 'barbeiro-mestre',
      );

      expect(data['date'], '2026-11-16');
      expect(data['timeSlot'], '12:00');
      expect(data['durationMinutes'], 60);
      expect(data['reason'], 'Almoço / Intervalo');
      expect(data['professionalId'], 'barbeiro-mestre');
      expect(data['createdAt'], isA<String>());
    });

    test('buildValidatedBlockedSlotMap rejeita durationMinutes inválido ou data/horário malformados', () {
      expect(
        () => BarbershopAdminService.buildValidatedBlockedSlotMap(
          date: '2026-11-16',
          timeSlot: '12:00',
          durationMinutes: 0,
          reason: 'Almoço',
        ),
        throwsArgumentError,
      );

      expect(
        () => BarbershopAdminService.buildValidatedBlockedSlotMap(
          date: '16/11/2026',
          timeSlot: '12:00',
          durationMinutes: 30,
          reason: 'Almoço',
        ),
        throwsArgumentError,
      );

      expect(
        () => BarbershopAdminService.buildValidatedBlockedSlotMap(
          date: '2026-11-16',
          timeSlot: '12h00',
          durationMinutes: 30,
          reason: 'Almoço',
        ),
        throwsArgumentError,
      );
    });

    test('buildValidatedServiceMap e buildValidatedProfessionalMap validam campos exigidos pelas Firestore Rules', () {
      final svcMap = BarbershopAdminService.buildValidatedServiceMap(sampleService);
      expect(svcMap['id'], 'corte-tradicional');
      expect(svcMap['name'], 'Corte Tradicional');
      expect(svcMap['price'], 45.0);
      expect(svcMap['durationMinutes'], 30);
      expect(svcMap['isActive'], isTrue);

      final profMap = BarbershopAdminService.buildValidatedProfessionalMap(sampleProfessional);
      expect(profMap['id'], 'barbeiro-mestre');
      expect(profMap['name'], 'Lucas Ferreira');
      expect(profMap['specialties'], equals(['Mestre Barbeiro']));
      expect(profMap['workStartHour'], '09:00');
      expect(profMap['workEndHour'], '19:00');
      expect(profMap['isActive'], isTrue);
    });
  });

  group('9. Segurança IDOR, Cancelamento e Reagendamento via Cloud Functions', () {
    test('checkBookingStatus envia bookingAccessToken e propaga erro permission-denied quando não autorizado', () async {
      final service = BarberBookingService(
        callableInvoker: (functionName, payload) async {
          expect(functionName, 'checkBarbershopBookingStatus');
          if (payload['bookingAccessToken'] != 'token_valido_123') {
            throw FirebaseFunctionsException(
              code: 'permission-denied',
              message: 'Acesso negado à reserva.',
            );
          }
          return <String, dynamic>{
            'appointmentId': payload['appointmentId'],
            'status': 'confirmed',
            'paymentStatus': 'paid',
            'isConfirmed': true,
            'isExpired': false,
            'isCanceled': false,
          };
        },
      );

      // Sem token -> Lança BarberBackendException(code: 'permission-denied')
      await expectLater(
        () => service.checkBookingStatus('appt_123'),
        throwsA(
          isA<BarberBackendException>().having(
            (e) => e.code,
            'code',
            'permission-denied',
          ),
        ),
      );

      // Com token válido -> Retorna status oficial
      final res = await service.checkBookingStatus(
        'appt_123',
        bookingAccessToken: 'token_valido_123',
      );
      expect(res.isConfirmed, isTrue);
      expect(res.paymentStatus, 'paid');
    });

    test('cancelAppointment e rescheduleAppointment invocam Cloud Functions transacionais com bookingAccessToken', () async {
      final calls = <String>[];
      final service = BarberBookingService(
        callableInvoker: (functionName, payload) async {
          calls.add(functionName);
          if (functionName == 'cancelBarbershopBooking') {
            expect(payload['appointmentId'], 'appt_999');
            expect(payload['bookingAccessToken'], 'tok_999');
            expect(payload['reason'], 'Imprevisto');
            return <String, dynamic>{'status': 'canceled'};
          }
          if (functionName == 'rescheduleBarbershopBooking') {
            expect(payload['appointmentId'], 'appt_999');
            expect(payload['newDate'], '2026-11-18');
            expect(payload['newTimeSlot'], '15:30');
            expect(payload['bookingAccessToken'], 'tok_999');
            return <String, dynamic>{
              'date': '2026-11-18',
              'timeSlot': '15:30',
            };
          }
          throw UnimplementedError();
        },
      );

      await service.rescheduleAppointment(
        appointmentId: 'appt_999',
        newDate: DateTime(2026, 11, 18),
        newTimeSlot: '15:30',
        bookingAccessToken: 'tok_999',
      );

      await service.cancelAppointment(
        'appt_999',
        bookingAccessToken: 'tok_999',
        reason: 'Imprevisto',
      );

      expect(
        calls,
        equals(['rescheduleBarbershopBooking', 'cancelBarbershopBooking']),
      );
    });
  });

  group('10. Validação de UI, Formulários e Permissões de Funcionários nas Telas', () {
    testWidgets(
      'BookingPaymentScreen exibe valores (30% sinal / 70% restante), aviso claro sem Mercado Pago e botões de gestão da reserva',
      (tester) async {
        final fakeBookingService = BarberBookingService(
          callableInvoker: (functionName, payload) async {
            if (functionName == 'checkBarbershopBookingStatus') {
              return <String, dynamic>{
                'appointmentId': 'appt_ui_1',
                'status': 'pending_payment',
                'paymentStatus': 'pending',
                'isConfirmed': false,
                'isExpired': false,
                'isCanceled': false,
              };
            }
            return <String, dynamic>{};
          },
        );

        final appointment = BarberAppointment(
          id: 'appt_ui_1',
          serviceId: 'corte-tradicional',
          serviceName: 'Corte Tradicional',
          servicePrice: 45.0,
          depositAmount: 13.5,
          remainingAmount: 31.5,
          durationMinutes: 30,
          professionalId: 'barbeiro-mestre',
          professionalName: 'Lucas Ferreira',
          clientName: 'Carlos UI',
          clientPhone: '11999998888',
          date: '2026-11-18',
          timeSlot: '14:00',
          status: 'pending_payment',
          paymentStatus: 'pending',
          bookingAccessToken: 'tok_secret_ui_123456',
          createdAt: DateTime.now(),
          paymentExpiresAt: DateTime.now().add(const Duration(minutes: 15)),
        );

        await tester.pumpWidget(
          MaterialApp(
            home: BookingPaymentScreen(
              appointment: appointment,
              barbershopWhatsApp: '5511999999999',
              bookingService: fakeBookingService,
            ),
          ),
        );
        await tester.pump();

        expect(find.textContaining('Corte Tradicional'), findsWidgets);
        expect(find.textContaining('13,50'), findsWidgets);
        expect(find.textContaining('31,50'), findsWidgets);
        expect(
          find.textContaining('As credenciais do Mercado Pago não estão configuradas'),
          findsOneWidget,
        );
        expect(find.text('Remarcar Horário'), findsOneWidget);
        expect(find.text('Cancelar Reserva'), findsOneWidget);
      },
    );

    testWidgets(
      'BarbershopAdminDashboardScreen exibe todas as 5 abas para proprietário e restringe ações para funcionário com viewAppointments',
      (tester) async {
        final fakeAdminService = _FakeBarbershopAdminService();

        // 1. Proprietário vê todas as 5 abas e botões de gestão
        await tester.pumpWidget(
          MaterialApp(
            home: BarbershopAdminDashboardScreen(
              access: StoreAccess.owner,
              adminService: fakeAdminService,
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Agenda'), findsOneWidget);
        expect(find.text('Serviços'), findsOneWidget);
        expect(find.text('Profissionais'), findsOneWidget);
        expect(find.text('Bloqueios'), findsOneWidget);
        expect(find.text('Equipe & Logs'), findsOneWidget);
        expect(find.text('Cliente Real'), findsOneWidget);

        // 2. Funcionário apenas com viewAppointments não vê o botão de cadastrar funcionário na aba Equipe & Logs
        final restrictedAccess = StoreAccess.fromClaims(<String, dynamic>{
          'employee': true,
          'permissions': <String>['viewAppointments'],
        });

        await tester.pumpWidget(
          MaterialApp(
            home: BarbershopAdminDashboardScreen(
              access: restrictedAccess,
              adminService: fakeAdminService,
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Agenda permanece visível para consulta
        expect(find.text('Cliente Real'), findsOneWidget);

        // Navega para a aba Equipe & Logs e verifica que a gestão é exclusiva do proprietário
        await tester.tap(find.text('Equipe & Logs'));
        await tester.pumpAndSettle();
        expect(find.text('Novo Funcionário'), findsNothing);
      },
    );
  });
}
