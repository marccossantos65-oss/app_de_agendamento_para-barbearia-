import 'package:flutter/material.dart';
import '../../config/client_config.dart';
import '../../config/client_theme.dart';

/// Ponto de acesso central ao tema do aplicativo, compatível com chamadas existentes.
/// Delega a construção do tema para [ClientTheme.buildTheme] utilizando a configuração
/// ativa de [ClientConfig.current].
class AppTheme {
  AppTheme._();

  static ThemeData get darkTheme => ClientTheme.buildTheme(ClientConfig.current);
}
