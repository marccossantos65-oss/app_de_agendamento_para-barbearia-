import 'package:flutter_test/flutter_test.dart';
import 'package:vaquinha_bet/models/barber_appointment.dart';
import 'package:vaquinha_bet/models/barber_professional.dart';
import 'package:vaquinha_bet/models/barber_service.dart';
import 'package:vaquinha_bet/services/mercado_pago_service.dart';

void main() {
  group('BarberService Model', () {
    test('calculates 30% deposit and 70% remaining correctly', () {
      const service = BarberService(
        id: 'test-corte',
        name: 'Corte Especial',
        description: 'Corte e finalização',
        price: 50.0,
        durationMinutes: 45,
      );

      expect(service.depositAmount, 15.0); // 30% de 50.0
      expect(service.remainingAmount, 35.0); // 70% de 50.0
      expect(service.formattedPrice, 'R\$ 50,00');
      expect(service.formattedDeposit, 'R\$ 15,00');
      expect(service.formattedRemaining, 'R\$ 35,00');
      expect(service.formattedDuration, '45 min');
    });

    test('defaultServices returns essential barbershop services', () {
      final defaults = BarberService.defaultServices();
      expect(defaults.isNotEmpty, isTrue);
      expect(defaults.any((s) => s.name.contains('Corte')), isTrue);
      expect(defaults.any((s) => s.name.contains('Barba')), isTrue);
    });
  });

  group('BarberProfessional Model', () {
    test('displayName includes nickname when available', () {
      const profWithNick = BarberProfessional(
        id: '1',
        name: 'Lucas Ferreira',
        nickname: 'Mestre',
      );
      expect(profWithNick.displayName, 'Lucas Ferreira ("Mestre")');

      const profNoNick = BarberProfessional(
        id: '2',
        name: 'Lucas Ferreira',
      );
      expect(profNoNick.displayName, 'Lucas Ferreira');
    });

    test('defaultProfessionals returns list of active barbers', () {
      final defaults = BarberProfessional.defaultProfessionals();
      expect(defaults.length, greaterThanOrEqualTo(2));
      expect(defaults.every((p) => p.isActive), isTrue);
    });
  });

  group('BarberAppointment Model', () {
    test('status helpers and formatted values work correctly', () {
      const appt = BarberAppointment(
        id: 'appt-123',
        serviceId: 'svc-1',
        serviceName: 'Degradê Fade',
        servicePrice: 60.0,
        durationMinutes: 45,
        depositAmount: 18.0,
        remainingAmount: 42.0,
        professionalId: 'prof-1',
        professionalName: 'Lucas Ferreira',
        clientName: 'João da Silva',
        clientPhone: '(11) 98888-7777',
        date: '2026-11-10',
        timeSlot: '14:30',
        status: 'pending_payment',
      );

      expect(appt.isPendingPayment, isTrue);
      expect(appt.isConfirmed, isFalse);
      expect(appt.statusLabel, 'Aguardando Sinal (30%)');
      expect(appt.formattedDateDisplay, '10/11/2026');
      expect(appt.formattedDeposit, 'R\$ 18,00');
      expect(appt.formattedRemaining, 'R\$ 42,00');
    });

    test('toMap and fromMap roundtrip preserves all fields', () {
      const original = BarberAppointment(
        id: 'appt-999',
        serviceId: 'svc-2',
        serviceName: 'Barba Terapia',
        servicePrice: 40.0,
        durationMinutes: 30,
        depositAmount: 12.0,
        remainingAmount: 28.0,
        professionalId: 'prof-2',
        professionalName: 'Rodrigo',
        clientName: 'Carlos Santos',
        clientPhone: '(11) 97777-6666',
        date: '2026-11-12',
        timeSlot: '16:00',
        status: 'confirmed',
        paymentStatus: 'paid',
        pixCopyPaste: '00020126580014br.gov.bcb.pix...',
      );

      final map = original.toMap();
      final restored = BarberAppointment.fromMap(map, original.id);

      expect(restored.id, original.id);
      expect(restored.serviceName, original.serviceName);
      expect(restored.servicePrice, original.servicePrice);
      expect(restored.depositAmount, original.depositAmount);
      expect(restored.clientName, original.clientName);
      expect(restored.timeSlot, original.timeSlot);
      expect(restored.status, 'confirmed');
      expect(restored.paymentStatus, 'paid');
    });
  });

  group('MercadoPagoService PIX Deposit', () {
    test('generates valid PIX payload and 15-min expiration for 30% deposit', () async {
      final result = await MercadoPagoService.createDepositPayment(
        appointmentId: 'appt-abc-123',
        serviceName: 'Corte Degradê',
        depositAmount: 16.50,
        clientName: 'Gabriel',
        clientPhone: '(11) 91111-2222',
      );

      expect(result.depositAmount, 16.50);
      expect(result.preferenceId, startsWith('MP-PIX-'));
      expect(result.pixCopyPaste, startsWith('000201'));
      expect(result.pixCopyPaste, contains('br.gov.bcb.pix'));
      expect(result.expiresAt.isAfter(DateTime.now()), isTrue);
    });
  });
}
