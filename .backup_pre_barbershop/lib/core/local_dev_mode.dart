import 'package:flutter/foundation.dart';

/// Configuração de modo de desenvolvimento local.
///
/// Permite testar os fluxos do lojista (ativação, painel, produtos, pedidos)
/// sem depender de Cloud Functions implantadas, que exigem o plano Blaze do
/// Firebase e não podem ser publicadas neste estágio.
///
/// Em produção, [enabled] deve ser `false`. Todas as operações sensíveis
/// continuam delegadas às Cloud Functions e aos Custom Claims do Firebase Auth.
class LocalDevConfig {
  LocalDevConfig._();

  /// Ativa o modo de desenvolvimento local.
  ///
  /// Definido como `true` apenas para testes locais. Não altere para `true`
  /// em builds de produção.
  static const bool enabled = kDebugMode;

  /// UUID de desenvolvimento usado quando as Cloud Functions não estão
  /// disponíveis. Não é um usuário real do Firebase Auth.
  static const String devOwnerUid = 'dev_owner_0000000000000001';

  /// Código de loja de desenvolvimento usado em modo local.
  static const String devStoreCode = 'ABCDEFGH';

  /// Nome da empresa usado em modo local.
  static const String devCompanyName = 'Loja de Teste';

  /// Número de WhatsApp de desenvolvimento (formato internacional fictício).
  static const String devWhatsapp = '+5511900000000';
}
