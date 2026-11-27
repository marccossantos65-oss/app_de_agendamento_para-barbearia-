import 'package:flutter/material.dart';
import '../config/client_config.dart';

/// Identidade visual e metadados dinâmicos da cópia ativa do aplicativo.
///
/// Obtém seus valores diretamente de [ClientConfig.current], permitindo que cada
/// barbearia parceira possua sua própria marca, cores e nome sem alterar o código.
class AppIdentity {
  AppIdentity._();

  static String get appName => ClientConfig.current.appName;
  static const String codebaseVersion = '1.0.0+1';

  static Color get primary => ClientConfig.current.branding.primary;
  static Color get surface => ClientConfig.current.branding.surface;
  static Color get background => ClientConfig.current.branding.background;
  static Color get secondary => ClientConfig.current.branding.secondary;
  static Color get textPrimary => ClientConfig.current.branding.textPrimary;
  static Color get textSecondary => ClientConfig.current.branding.textSecondary;
  static Color get accent => ClientConfig.current.branding.accent;
  static Color get divider => ClientConfig.current.branding.divider;
  static Color get error => ClientConfig.current.branding.error;
}
