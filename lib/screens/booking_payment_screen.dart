import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';
import '../models/barber_appointment.dart';
import '../services/barber_booking_service.dart';

/// Tela de Pagamento do Sinal de 30% via Mercado Pago / PIX e Gestão da Reserva.
///
/// Preserva estritamente a identidade visual preta e dourada.
/// A confirmação ocorre exclusivamente por verificação no backend (webhook do Mercado Pago).
class BookingPaymentScreen extends StatefulWidget {
  const BookingPaymentScreen({
    super.key,
    required this.appointment,
    required this.barbershopWhatsApp,
    this.bookingService,
  });

  final BarberAppointment appointment;
  final String barbershopWhatsApp;
  final BarberBookingService? bookingService;

  @override
  State<BookingPaymentScreen> createState() => _BookingPaymentScreenState();
}

class _BookingPaymentScreenState extends State<BookingPaymentScreen> {
  late final BarberBookingService _bookingService;
  late BarberAppointment _appointment;
  Timer? _countdownTimer;
  Timer? _statusPollingTimer;
  Duration _remainingTime = const Duration(minutes: 15);
  bool _checking = false;
  bool _copied = false;
  bool _processingAction = false;

  @override
  void initState() {
    super.initState();
    _bookingService = widget.bookingService ?? BarberBookingService();
    _appointment = widget.appointment;
    _startCountdown();
    _startStatusPolling();
  }

  void _startCountdown() {
    _countdownTimer?.cancel();
    if (_appointment.isConfirmed || _appointment.isCanceled) {
      _remainingTime = Duration.zero;
      return;
    }
    final expiresAt = _appointment.paymentExpiresAt ??
        DateTime.now().add(const Duration(minutes: 15));
    _remainingTime = expiresAt.difference(DateTime.now());
    if (_remainingTime.isNegative) _remainingTime = Duration.zero;

    _countdownTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) return;
      setState(() {
        final rem = expiresAt.difference(DateTime.now());
        if (rem.isNegative) {
          _remainingTime = Duration.zero;
          _countdownTimer?.cancel();
          _statusPollingTimer?.cancel();
        } else {
          _remainingTime = rem;
        }
      });
    });
  }

  void _startStatusPolling() {
    _statusPollingTimer?.cancel();
    if (_appointment.isConfirmed || _appointment.isCanceled) return;

    // Polling a cada 6 segundos para detecção em tempo real do webhook
    _statusPollingTimer = Timer.periodic(const Duration(seconds: 6), (_) {
      if (!mounted ||
          _appointment.isConfirmed ||
          _appointment.isCanceled ||
          _remainingTime == Duration.zero) {
        _statusPollingTimer?.cancel();
        return;
      }
      _checkPaymentStatus(silent: true);
    });
  }

  @override
  void dispose() {
    _countdownTimer?.cancel();
    _statusPollingTimer?.cancel();
    super.dispose();
  }

  void _copyPixCode() {
    final code = (_appointment.pixCopyPaste ?? '').trim();
    if (code.isNotEmpty) {
      Clipboard.setData(ClipboardData(text: code));
      setState(() => _copied = true);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Código PIX Copia e Cola copiado com sucesso!'),
          backgroundColor: Color(0xFF2E7D32),
          duration: Duration(seconds: 2),
        ),
      );
    }
  }

  void _copyBookingCredentials() {
    final token = _appointment.bookingAccessToken ?? '';
    final text = token.isNotEmpty
        ? 'Reserva: ${_appointment.id}\nChave de Acesso: $token'
        : 'Reserva: ${_appointment.id}';
    Clipboard.setData(ClipboardData(text: text));
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text(
          'Código da reserva e chave de acesso copiados para a área de transferência!',
        ),
        backgroundColor: Color(0xFF2E7D32),
      ),
    );
  }

  Uint8List? _decodeQrCodeBytes() {
    final raw = (_appointment.pixQrCode ?? '').trim();
    if (raw.isEmpty) return null;
    
    var cleaned = raw.contains(',') ? raw.split(',').last.trim() : raw;
    cleaned = cleaned.replaceAll(RegExp(r'\s+'), '');
    
    final padding = cleaned.length % 4;
    if (padding != 0) {
      cleaned += '=' * (4 - padding);
    }
    
    try {
      return base64Decode(cleaned);
    } catch (e) {
      debugPrint('Erro ao decodificar QR Code Base64: $e');
      return null;
    }
  }

  /// Verifica o status oficial do pagamento junto ao backend
  Future<void> _checkPaymentStatus({bool silent = false}) async {
    if (_checking) return;
    if (!silent) setState(() => _checking = true);

    try {
      final result = await _bookingService.checkBookingStatus(
        _appointment.id,
        bookingAccessToken: _appointment.bookingAccessToken,
      );
      if (!mounted) return;

      if (result.isConfirmed && !_appointment.isConfirmed) {
        _statusPollingTimer?.cancel();
        setState(() {
          _appointment = _appointment.copyWith(
            status: 'confirmed',
            paymentStatus: 'paid',
          );
        });

        if (!silent) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text(
                'Sinal confirmado com sucesso! Seu horário está garantido.',
              ),
              backgroundColor: Color(0xFF2E7D32),
              duration: Duration(seconds: 4),
            ),
          );
        }
      } else if (result.isCanceled && !_appointment.isCanceled) {
        _statusPollingTimer?.cancel();
        _countdownTimer?.cancel();
        setState(() {
          _appointment = _appointment.copyWith(status: result.status);
        });
      } else if (!silent) {
        if (result.isExpired) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('O prazo de 15 minutos para o sinal expirou.'),
              backgroundColor: Colors.red,
            ),
          );
        } else {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text(
                'Aguardando compensação do PIX pelo banco... Tente novamente em instantes.',
              ),
              backgroundColor: Color(0xFF1E1E1E),
            ),
          );
        }
      }
    } catch (e) {
      if (!mounted || silent) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('$e'),
          backgroundColor: Colors.redAccent,
        ),
      );
    } finally {
      if (mounted && !silent) {
        setState(() => _checking = false);
      }
    }
  }

  Future<void> _confirmCancelBooking() async {
    final reasonCtrl = TextEditingController();
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF1E1E1E),
        title: const Text(
          'Cancelar Agendamento',
          style: TextStyle(color: Color(0xFFD4AF37)),
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Tem certeza que deseja cancelar este agendamento? O horário será liberado imediatamente.',
              style: TextStyle(color: Colors.white70, fontSize: 13),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: reasonCtrl,
              decoration: const InputDecoration(
                labelText: 'Motivo (opcional)',
                hintText: 'Ex: Imprevisto no trabalho',
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Voltar', style: TextStyle(color: Colors.grey)),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.redAccent,
              foregroundColor: Colors.white,
            ),
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Confirmar Cancelamento'),
          ),
        ],
      ),
    );

    if (confirmed != true || !mounted) return;

    setState(() => _processingAction = true);
    try {
      await _bookingService.cancelAppointment(
        _appointment.id,
        bookingAccessToken: _appointment.bookingAccessToken,
        reason: reasonCtrl.text.trim(),
      );
      if (!mounted) return;
      _countdownTimer?.cancel();
      _statusPollingTimer?.cancel();
      setState(() {
        _appointment = _appointment.copyWith(status: 'canceled');
        _processingAction = false;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Agendamento cancelado com sucesso.'),
          backgroundColor: Color(0xFF2E7D32),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _processingAction = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('$e'),
          backgroundColor: Colors.redAccent,
        ),
      );
    }
  }

  Future<void> _showRescheduleDialog() async {
    DateTime selectedDate =
        DateTime.tryParse(_appointment.date) ?? DateTime.now();
    if (selectedDate.isBefore(DateTime.now())) {
      selectedDate = DateTime.now();
    }
    final timeCtrl = TextEditingController(text: _appointment.timeSlot);
    final reasonCtrl = TextEditingController();

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) {
          final formattedDate =
              '${selectedDate.day.toString().padLeft(2, '0')}/${selectedDate.month.toString().padLeft(2, '0')}/${selectedDate.year}';
          return AlertDialog(
            backgroundColor: const Color(0xFF1E1E1E),
            title: const Text(
              'Remarcar Agendamento',
              style: TextStyle(color: Color(0xFFD4AF37)),
            ),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Text(
                    'Escolha a nova data e horário. O servidor verificará a disponibilidade real do profissional.',
                    style: TextStyle(color: Colors.white70, fontSize: 13),
                  ),
                  const SizedBox(height: 16),
                  OutlinedButton.icon(
                    onPressed: () async {
                      final picked = await showDatePicker(
                        context: ctx,
                        initialDate: selectedDate,
                        firstDate: DateTime.now(),
                        lastDate: DateTime.now().add(const Duration(days: 60)),
                      );
                      if (picked != null) {
                        setDialogState(() => selectedDate = picked);
                      }
                    },
                    icon: const Icon(
                      Icons.calendar_today,
                      color: Color(0xFFD4AF37),
                      size: 18,
                    ),
                    label: Text(
                      'Nova Data: $formattedDate',
                      style: const TextStyle(color: Colors.white),
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: timeCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Novo Horário (HH:mm)',
                      hintText: 'Ex: 15:30',
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: reasonCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Observação (opcional)',
                    ),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(ctx).pop(false),
                child:
                    const Text('Cancelar', style: TextStyle(color: Colors.grey)),
              ),
              ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFFD4AF37),
                  foregroundColor: Colors.black,
                ),
                onPressed: () => Navigator.of(ctx).pop(true),
                child: const Text('Confirmar Novo Horário'),
              ),
            ],
          );
        },
      ),
    );

    if (confirmed != true || !mounted) return;

    setState(() => _processingAction = true);
    try {
      final res = await _bookingService.rescheduleAppointment(
        appointmentId: _appointment.id,
        newDate: selectedDate,
        newTimeSlot: timeCtrl.text.trim(),
        bookingAccessToken: _appointment.bookingAccessToken,
        reason: reasonCtrl.text.trim(),
      );
      if (!mounted) return;
      setState(() {
        _appointment = _appointment.copyWith(
          date: res['date'] as String? ??
              '${selectedDate.year.toString().padLeft(4, '0')}-${selectedDate.month.toString().padLeft(2, '0')}-${selectedDate.day.toString().padLeft(2, '0')}',
          timeSlot: res['timeSlot'] as String? ?? timeCtrl.text.trim(),
          professionalId:
              res['professionalId'] as String? ?? _appointment.professionalId,
          professionalName: res['professionalName'] as String? ??
              _appointment.professionalName,
        );
        _processingAction = false;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Horário remarcado com sucesso!'),
          backgroundColor: Color(0xFF2E7D32),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _processingAction = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('$e'),
          backgroundColor: Colors.redAccent,
        ),
      );
    }
  }

  Future<void> _openWhatsAppReceipt() async {
    final digits = widget.barbershopWhatsApp.replaceAll(RegExp(r'\D'), '');
    final msg = Uri.encodeComponent(
      'Olá! Realizei o agendamento na barbearia:\n'
      '• Código: ${_appointment.id}\n'
      '• Cliente: ${_appointment.clientName}\n'
      '• Serviço: ${_appointment.serviceName}\n'
      '• Barbeiro: ${_appointment.professionalName}\n'
      '• Data: ${_appointment.formattedDateDisplay} às ${_appointment.timeSlot}\n'
      '• Sinal (30%): ${_appointment.formattedDeposit}\n'
      '• Restante no local: ${_appointment.formattedRemaining}\n\n'
      'Segue meu comprovante do sinal!',
    );
    final url = Uri.parse('https://wa.me/$digits?text=$msg');
    try {
      await launchUrl(url, mode: LaunchMode.externalApplication);
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Não foi possível abrir o WhatsApp: $digits')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final minutes =
        _remainingTime.inMinutes.remainder(60).toString().padLeft(2, '0');
    final seconds =
        _remainingTime.inSeconds.remainder(60).toString().padLeft(2, '0');
    final isExpired = (_remainingTime == Duration.zero &&
            !_appointment.isConfirmed &&
            !_appointment.isCanceled) ||
        _appointment.status == 'expired';
    final isCanceled = _appointment.status == 'canceled';
    final hasPixPayload =
        (_appointment.pixCopyPaste ?? '').trim().isNotEmpty;
    final qrBytes = _decodeQrCodeBytes();

    return Scaffold(
      backgroundColor: const Color(0xFF121212),
      appBar: AppBar(
        title: const Text('Pagamento do Sinal (30%)'),
        backgroundColor: Colors.black,
        elevation: 0,
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 500),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // Header com status
                Container(
                  padding: const EdgeInsets.all(20),
                  decoration: BoxDecoration(
                    color: _appointment.isConfirmed
                        ? const Color(0xFF1B5E20).withOpacity(0.3)
                        : (isExpired || isCanceled)
                            ? Colors.red.withOpacity(0.2)
                            : const Color(0xFF1E1E1E),
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(
                      color: _appointment.isConfirmed
                          ? const Color(0xFF4CAF50)
                          : (isExpired || isCanceled)
                              ? Colors.red
                              : const Color(0xFFD4AF37), // Dourado
                      width: 1.5,
                    ),
                  ),
                  child: Column(
                    children: [
                      Icon(
                        _appointment.isConfirmed
                            ? Icons.check_circle
                            : isCanceled
                                ? Icons.cancel
                                : isExpired
                                    ? Icons.timer_off
                                    : Icons.schedule,
                        size: 48,
                        color: _appointment.isConfirmed
                            ? const Color(0xFF4CAF50)
                            : (isExpired || isCanceled)
                                ? Colors.red
                                : const Color(0xFFD4AF37),
                      ),
                      const SizedBox(height: 12),
                      Text(
                        _appointment.isConfirmed
                            ? 'Agendamento Confirmado!'
                            : isCanceled
                                ? 'Reserva Cancelada'
                                : isExpired
                                    ? 'Tempo Expirado'
                                    : 'Garanta seu Horário',
                        style: const TextStyle(
                          fontSize: 20,
                          fontWeight: FontWeight.bold,
                          color: Colors.white,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        _appointment.isConfirmed
                            ? 'O sinal de 30% foi recebido. Te esperamos na barbearia!'
                            : isCanceled
                                ? 'Esta reserva foi cancelada e o horário foi liberado.'
                                : isExpired
                                    ? 'O prazo de 15 minutos para o sinal encerrou. Faça uma nova reserva.'
                                    : 'Pague o sinal de 30% via PIX em até $minutes:$seconds para confirmar sua reserva.',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 14,
                          color: Colors.grey.shade400,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 20),

                // Resumo do agendamento
                Container(
                  padding: const EdgeInsets.all(20),
                  decoration: BoxDecoration(
                    color: const Color(0xFF1E1E1E),
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: Colors.white10),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Resumo da Reserva',
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.bold,
                          color: Color(0xFFD4AF37),
                        ),
                      ),
                      const Divider(color: Colors.white12, height: 24),
                      _buildSummaryRow(
                        Icons.cut,
                        'Serviço',
                        _appointment.serviceName,
                      ),
                      const SizedBox(height: 10),
                      _buildSummaryRow(
                        Icons.person,
                        'Profissional',
                        _appointment.professionalName,
                      ),
                      const SizedBox(height: 10),
                      _buildSummaryRow(
                        Icons.calendar_today,
                        'Data',
                        _appointment.formattedDateDisplay,
                      ),
                      const SizedBox(height: 10),
                      _buildSummaryRow(
                        Icons.access_time,
                        'Horário',
                        _appointment.timeSlot,
                      ),
                      const SizedBox(height: 10),
                      _buildSummaryRow(
                        Icons.badge,
                        'Cliente',
                        _appointment.clientName,
                      ),
                      const Divider(color: Colors.white12, height: 24),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          const Expanded(
                            child: Text(
                              'Valor Total do Serviço:',
                              style: TextStyle(color: Colors.white70),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Text(
                            _appointment.formattedPrice,
                            style: const TextStyle(
                              color: Colors.white,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          const Expanded(
                            child: Text(
                              'Sinal para Reserva (30%):',
                              style: TextStyle(
                                color: Color(0xFFD4AF37),
                                fontWeight: FontWeight.bold,
                                fontSize: 15,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Text(
                            _appointment.formattedDeposit,
                            style: const TextStyle(
                              color: Color(0xFFD4AF37),
                              fontWeight: FontWeight.bold,
                              fontSize: 18,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Expanded(
                            child: Text(
                              'Restante no balcão (70%):',
                              style: TextStyle(
                                color: Colors.grey.shade400,
                                fontSize: 13,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Text(
                            _appointment.formattedRemaining,
                            style: TextStyle(
                              color: Colors.grey.shade400,
                              fontSize: 13,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),

                // Credenciais seguras da reserva (Código + Chave de Acesso)
                Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: const Color(0xFF1E1E1E),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: Colors.white12),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          const Icon(
                            Icons.vpn_key_outlined,
                            color: Color(0xFFD4AF37),
                            size: 18,
                          ),
                          const SizedBox(width: 8),
                          const Expanded(
                            child: Text(
                              'Credenciais para Consultar / Remarcar',
                              style: TextStyle(
                                color: Color(0xFFD4AF37),
                                fontWeight: FontWeight.bold,
                                fontSize: 13,
                              ),
                            ),
                          ),
                          TextButton.icon(
                            onPressed: _copyBookingCredentials,
                            icon: const Icon(
                              Icons.copy,
                              size: 14,
                              color: Color(0xFFD4AF37),
                            ),
                            label: const Text(
                              'Copiar',
                              style: TextStyle(
                                color: Color(0xFFD4AF37),
                                fontSize: 12,
                              ),
                            ),
                          ),
                        ],
                      ),
                      SelectableText(
                        'Código da Reserva: ${_appointment.id}',
                        style: const TextStyle(
                          color: Colors.white70,
                          fontSize: 12,
                          fontFamily: 'monospace',
                        ),
                      ),
                      if ((_appointment.bookingAccessToken ?? '')
                          .isNotEmpty) ...[
                        const SizedBox(height: 4),
                        SelectableText(
                          'Chave de Acesso: ${_appointment.bookingAccessToken}',
                          style: const TextStyle(
                            color: Colors.white70,
                            fontSize: 12,
                            fontFamily: 'monospace',
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(height: 20),

                // Área do PIX (se não estiver confirmado, não cancelado e não expirado)
                if (!_appointment.isConfirmed && !isExpired && !isCanceled) ...[
                  Container(
                    padding: const EdgeInsets.all(20),
                    decoration: BoxDecoration(
                      color: const Color(0xFF1E1E1E),
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(
                        color: const Color(0xFFD4AF37).withOpacity(0.5),
                      ),
                    ),
                    child: Column(
                      children: [
                        Row(
                          children: [
                            Container(
                              padding: const EdgeInsets.all(8),
                              decoration: BoxDecoration(
                                color:
                                    const Color(0xFFD4AF37).withOpacity(0.2),
                                shape: BoxShape.circle,
                              ),
                              child: const Icon(
                                Icons.pix,
                                color: Color(0xFFD4AF37),
                                size: 24,
                              ),
                            ),
                            const SizedBox(width: 12),
                            const Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    'Pague com PIX (Mercado Pago)',
                                    style: TextStyle(
                                      fontWeight: FontWeight.bold,
                                      color: Colors.white,
                                      fontSize: 15,
                                    ),
                                  ),
                                  Text(
                                    'Aprovação automática via confirmação oficial',
                                    style: TextStyle(
                                      color: Colors.grey,
                                      fontSize: 12,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 16),
                        if (hasPixPayload) ...[
                          if (qrBytes != null) ...[
                            Container(
                              padding: const EdgeInsets.all(12),
                              decoration: BoxDecoration(
                                color: Colors.white,
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: Image.memory(
                                qrBytes,
                                width: 200,
                                height: 200,
                                fit: BoxFit.contain,
                              ),
                            ),
                            const SizedBox(height: 14),
                          ],
                          Container(
                            width: double.infinity,
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                              color: Colors.black26,
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(color: Colors.white10),
                            ),
                            child: SelectableText(
                              _appointment.pixCopyPaste!,
                              maxLines: 3,
                              style: const TextStyle(
                                color: Colors.white70,
                                fontFamily: 'monospace',
                                fontSize: 12,
                              ),
                            ),
                          ),
                          const SizedBox(height: 14),
                          SizedBox(
                            width: double.infinity,
                            child: ElevatedButton.icon(
                              onPressed: _copyPixCode,
                              icon: Icon(_copied ? Icons.check : Icons.copy),
                              label: Text(
                                _copied
                                    ? 'PIX Copiado!'
                                    : 'Copiar Código PIX Copia e Cola',
                              ),
                              style: ElevatedButton.styleFrom(
                                backgroundColor: const Color(0xFFD4AF37),
                                foregroundColor: Colors.black,
                                padding:
                                    const EdgeInsets.symmetric(vertical: 14),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(10),
                                ),
                              ),
                            ),
                          ),
                        ] else ...[
                          Container(
                            padding: const EdgeInsets.all(14),
                            decoration: BoxDecoration(
                              color: Colors.amber.withOpacity(0.1),
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(
                                color: const Color(0xFFD4AF37).withOpacity(0.6),
                              ),
                            ),
                            child: const Column(
                              children: [
                                Icon(
                                  Icons.info_outline,
                                  color: Color(0xFFD4AF37),
                                  size: 28,
                                ),
                                SizedBox(height: 8),
                                Text(
                                  'Geração automática de PIX indisponível neste ambiente',
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                    color: Colors.white,
                                    fontWeight: FontWeight.bold,
                                    fontSize: 13,
                                  ),
                                ),
                                SizedBox(height: 6),
                                Text(
                                  'As credenciais do Mercado Pago não estão configuradas no servidor. '
                                  'Sua pré-reserva permanece aguardando pagamento do sinal de 30%. '
                                  'Entre em contato com a barbearia pelo WhatsApp abaixo para concluir a confirmação.',
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                    color: Colors.white70,
                                    fontSize: 12,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                        const SizedBox(height: 12),
                        OutlinedButton.icon(
                          onPressed: _checking
                              ? null
                              : () => _checkPaymentStatus(silent: false),
                          icon: _checking
                              ? const SizedBox(
                                  width: 16,
                                  height: 16,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: Color(0xFFD4AF37),
                                  ),
                                )
                              : const Icon(
                                  Icons.refresh,
                                  color: Color(0xFFD4AF37),
                                ),
                          label: Text(
                            _checking
                                ? 'Verificando...'
                                : 'Verificar status do pagamento',
                            style: const TextStyle(color: Colors.white),
                          ),
                          style: OutlinedButton.styleFrom(
                            side: const BorderSide(color: Colors.white24),
                            padding: const EdgeInsets.symmetric(vertical: 12),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(10),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 20),
                ],

                // Ações de Reagendamento e Cancelamento da Reserva
                if (!isCanceled && !_appointment.isCompleted) ...[
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed:
                              _processingAction ? null : _showRescheduleDialog,
                          icon: const Icon(
                            Icons.edit_calendar,
                            color: Color(0xFFD4AF37),
                            size: 18,
                          ),
                          label: const Text(
                            'Remarcar Horário',
                            style: TextStyle(color: Color(0xFFD4AF37)),
                          ),
                          style: OutlinedButton.styleFrom(
                            side: const BorderSide(color: Color(0xFFD4AF37)),
                            padding: const EdgeInsets.symmetric(vertical: 12),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(10),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed:
                              _processingAction ? null : _confirmCancelBooking,
                          icon: const Icon(
                            Icons.cancel_outlined,
                            color: Colors.redAccent,
                            size: 18,
                          ),
                          label: const Text(
                            'Cancelar Reserva',
                            style: TextStyle(color: Colors.redAccent),
                          ),
                          style: OutlinedButton.styleFrom(
                            side: const BorderSide(color: Colors.redAccent),
                            padding: const EdgeInsets.symmetric(vertical: 12),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(10),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                ],

                // Botão de WhatsApp para enviar comprovante ou tirar dúvidas
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton.icon(
                    onPressed: _openWhatsAppReceipt,
                    icon: const Icon(Icons.chat, color: Colors.white),
                    label: const Text(
                      'Falar com a Barbearia no WhatsApp',
                      style: TextStyle(fontWeight: FontWeight.bold),
                    ),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF25D366),
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(vertical: 16),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 16),

                // Botão voltar à página inicial
                TextButton.icon(
                  onPressed: () => Navigator.of(context).pop(),
                  icon: const Icon(Icons.arrow_back, color: Colors.white70),
                  label: const Text(
                    'Voltar ao Início',
                    style: TextStyle(color: Colors.white70),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildSummaryRow(IconData icon, String label, String value) {
    return Row(
      children: [
        Icon(icon, size: 18, color: const Color(0xFFD4AF37)),
        const SizedBox(width: 10),
        Text('$label: ', style: const TextStyle(color: Colors.white70)),
        Expanded(
          child: Text(
            value,
            textAlign: TextAlign.end,
            style: const TextStyle(
              color: Colors.white,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      ],
    );
  }
}
