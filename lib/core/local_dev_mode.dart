import 'package:flutter/foundation.dart';

/// Configuração de ambiente de desenvolvimento local da Barbearia MVP-v.
class LocalDevConfig {
  LocalDevConfig._();

  /// Ativa recursos de diagnóstico em modo debug local.
  static const bool enabled = kDebugMode;

  /// Define se os SDKs do Firebase devem se conectar aos emuladores locais.
  /// Desativado por padrão (false) para conectar diretamente ao Firebase de produção (Blaze).
  /// Para usar emuladores locais, passe: --dart-define=USE_FIREBASE_EMULATORS=true
  static const bool useFirebaseEmulators = bool.fromEnvironment(
    'USE_FIREBASE_EMULATORS',
    defaultValue: false,
  );

  /// Host padrão para conexão aos emuladores locais
  static const String defaultHost = 'localhost';

  /// Portas padronizadas dos emuladores conforme firebase.json
  static const int authPort = 9099;
  static const int firestorePort = 8080;
  static const int functionsPort = 5001;
}
