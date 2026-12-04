import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../../models/barber_appointment.dart';

/// Card reutilizável para exibição de um agendamento na aba Agenda do Painel do Barbeiro.
class AgendamentoCard extends StatelessWidget {
  const AgendamentoCard({
    super.key,
    required this.appointment,
  });

  final BarberAppointment appointment;

  static const Color _surfaceColor = Color(0xFF1E1E1E);
  static const Color _goldColor = Color(0xFFD4AF37);
  static const Color _whatsAppGreen = Color(0xFF25D366);

  ({String label, Color color}) _resolvePaymentBadge() {
    final normalizedStatus = appointment.status.trim().toLowerCase();
    final normalizedPayment = appointment.paymentStatus.trim().toLowerCase();

    if (normalizedStatus == 'expired') {
      return (label: 'EXPIRADO', color: Colors.redAccent);
    }
    if (normalizedStatus == 'canceled') {
      return (label: 'CANCELADO', color: Colors.redAccent);
    }
    if (normalizedPayment == 'paid' ||
        normalizedStatus == 'confirmed' ||
        normalizedStatus == 'completed') {
      return (label: 'PAGO', color: const Color(0xFF4CAF50));
    }
    return (label: 'PENDENTE', color: Colors.orangeAccent);
  }

  /// Normaliza o telefone removendo caracteres não numéricos e garantindo o DDI 55
  /// (inclusive para DDD 55 com 10 ou 11 dígitos).
  static String normalizePhoneForWhatsApp(String? rawPhone) {
    final digits = (rawPhone ?? '')
        .replaceAll(RegExp(r'\D'), '')
        .replaceFirst(RegExp(r'^0+'), '');

    if (digits.isEmpty) return '';
    if (digits.length == 10 || digits.length == 11) {
      return '55$digits';
    }
    if (digits.startsWith('55')) {
      return digits;
    }
    return '55$digits';
  }

  Future<void> _openWhatsApp(
    BuildContext context,
    String normalizedPhone,
    String clientName,
  ) async {
    final msg = Uri.encodeComponent(
      'Olá $clientName! Entro em contato referente ao seu agendamento na barbearia.',
    );
    final url = Uri.parse('https://wa.me/$normalizedPhone?text=$msg');

    try {
      final launched = await launchUrl(
        url,
        mode: LaunchMode.externalApplication,
      );
      if (!launched && context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Não foi possível abrir o WhatsApp.'),
          ),
        );
      }
    } catch (e) {
      if (kDebugMode) {
        debugPrint('[AgendamentoCard] Erro ao abrir WhatsApp: $e');
      }
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Não foi possível abrir o WhatsApp.'),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final timeText = appointment.timeSlot.trim().isNotEmpty
        ? appointment.timeSlot.trim()
        : '--:--';
    final clientName = appointment.clientName.trim().isNotEmpty
        ? appointment.clientName.trim()
        : 'Cliente não informado';
    final serviceName = appointment.serviceName.trim().isNotEmpty
        ? appointment.serviceName.trim()
        : 'Serviço não informado';
    final professionalName = appointment.professionalName.trim();
    final rawPhone = appointment.clientPhone.trim();
    final displayPhone =
        rawPhone.isNotEmpty ? rawPhone : 'Telefone não informado';
    final normalizedPhone = normalizePhoneForWhatsApp(rawPhone);
    final canOpenWhatsApp = normalizedPhone.length >= 10;

    final badge = _resolvePaymentBadge();

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: _surfaceColor,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: _goldColor.withOpacity(0.35)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 5,
                ),
                decoration: BoxDecoration(
                  color: _goldColor.withOpacity(0.16),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: _goldColor.withOpacity(0.45)),
                ),
                child: Text(
                  timeText,
                  style: const TextStyle(
                    color: _goldColor,
                    fontWeight: FontWeight.bold,
                    fontSize: 16,
                  ),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 4,
                ),
                decoration: BoxDecoration(
                  color: badge.color.withOpacity(0.18),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: badge.color),
                ),
                child: Text(
                  badge.label,
                  style: TextStyle(
                    color: badge.color,
                    fontSize: 11,
                    fontWeight: FontWeight.bold,
                    letterSpacing: 0.4,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Text(
            clientName,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 16,
              fontWeight: FontWeight.bold,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            serviceName,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: Colors.grey.shade300,
              fontSize: 13,
              fontWeight: FontWeight.w500,
            ),
          ),
          if (professionalName.isNotEmpty) ...[
            const SizedBox(height: 2),
            Text(
              'Barbeiro: $professionalName',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: Colors.grey.shade500,
                fontSize: 12,
              ),
            ),
          ],
          const Divider(color: Colors.white12, height: 22),
          Row(
            children: [
              Expanded(
                child: Row(
                  children: [
                    Icon(
                      Icons.phone_outlined,
                      size: 16,
                      color: Colors.grey.shade400,
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        displayPhone,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: rawPhone.isNotEmpty
                              ? Colors.white70
                              : Colors.white38,
                          fontSize: 13,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              ElevatedButton.icon(
                onPressed: canOpenWhatsApp
                    ? () => _openWhatsApp(context, normalizedPhone, clientName)
                    : null,
                icon: const Icon(Icons.chat, size: 16),
                label: const Text(
                  'Conversar',
                  style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
                ),
                style: ElevatedButton.styleFrom(
                  backgroundColor: _whatsAppGreen,
                  foregroundColor: Colors.white,
                  disabledBackgroundColor: Colors.white10,
                  disabledForegroundColor: Colors.white38,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 10,
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
