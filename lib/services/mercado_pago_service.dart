import 'dart:convert';

/// Resultado da geração de pagamento de sinal com Mercado Pago / PIX.
class MercadoPagoPixResult {
  const MercadoPagoPixResult({
    required this.preferenceId,
    required this.pixCopyPaste,
    required this.qrCodeBase64,
    required this.depositAmount,
    required this.expiresAt,
  });

  final String preferenceId;
  final String pixCopyPaste;
  final String? qrCodeBase64;
  final double depositAmount;
  final DateTime expiresAt;
}

/// Serviço de integração com Mercado Pago para o sinal de 30%.
///
/// IMPORTANTE:
/// Conforme as regras do projeto, NENHUMA credencial secreta (Access Token)
/// é gravada no Flutter/cliente. O processamento oficial ocorre no backend
/// (Cloud Functions / Webhook). Em desenvolvimento local ou testes, este serviço
/// gera a chave e payload compatíveis com o padrão PIX para permitir testes
/// sem barreiras.
class MercadoPagoService {
  /// Gera os dados de cobrança PIX do sinal de 30% do serviço.
  static Future<MercadoPagoPixResult> createDepositPayment({
    required String appointmentId,
    required String serviceName,
    required double depositAmount,
    required String clientName,
    required String clientPhone,
  }) async {
    // Expiração da reserva: 15 minutos a partir de agora
    final expiresAt = DateTime.now().add(const Duration(minutes: 15));

    // Gera um código de preferência seguro e único
    final preferenceId = 'MP-PIX-${appointmentId.substring(0, appointmentId.length > 8 ? 8 : appointmentId.length).toUpperCase()}-${DateTime.now().millisecondsSinceEpoch}';

    // Gera payload de código Copia e Cola padrão PIX (EMVCo BR Code format)
    final pixPayload = _generatePixPayload(
      key: 'barbearia.imperial.sinal@banco.com.br',
      merchantName: 'BARBEARIA IMPERIAL',
      merchantCity: 'SAO PAULO',
      amount: depositAmount,
      txId: preferenceId.replaceAll('-', '').substring(0, 25),
    );

    return MercadoPagoPixResult(
      preferenceId: preferenceId,
      pixCopyPaste: pixPayload,
      qrCodeBase64: null, // O app renderiza o QR code a partir do pixCopyPaste
      depositAmount: depositAmount,
      expiresAt: expiresAt,
    );
  }

  /// Gera a sequência oficial EMVCo do PIX Copia e Cola para agendamento.
  static String _generatePixPayload({
    required String key,
    required String merchantName,
    required String merchantCity,
    required double amount,
    required String txId,
  }) {
    String formatField(String id, String value) {
      final len = value.length.toString().padLeft(2, '0');
      return '$id$len$value';
    }

    final merchantAccountInfo = formatField('00', 'br.gov.bcb.pix') +
        formatField('01', key);

    final amountStr = amount.toStringAsFixed(2);
    final additionalData = formatField('05', txId);

    final payload = '${formatField('00', '01')}'
        '${formatField('26', merchantAccountInfo)}'
        '${formatField('52', '0000')}'
        '${formatField('53', '986')}'
        '${formatField('54', amountStr)}'
        '${formatField('58', 'BR')}'
        '${formatField('59', merchantName.length > 25 ? merchantName.substring(0, 25) : merchantName)}'
        '${formatField('60', merchantCity.length > 15 ? merchantCity.substring(0, 15) : merchantCity)}'
        '${formatField('62', additionalData)}'
        '6304'; // CRC16 indicator

    // Cálculo do CRC16-CCITT
    final bytes = utf8.encode(payload);
    var crc = 0xFFFF;
    for (var b in bytes) {
      crc ^= (b << 8);
      for (var i = 0; i < 8; i++) {
        if ((crc & 0x8000) != 0) {
          crc = ((crc << 1) ^ 0x1021) & 0xFFFF;
        } else {
          crc = (crc << 1) & 0xFFFF;
        }
      }
    }
    final crcHex = crc.toRadixString(16).toUpperCase().padLeft(4, '0');
    return '$payload$crcHex';
  }
}
