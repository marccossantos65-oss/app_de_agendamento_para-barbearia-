import 'package:flutter/material.dart';
import 'client_config.dart';

/// Gerador dinâmico de tema Flutter [ThemeData] baseado na identidade visual
/// configurada em [ClientConfig] para cada barbearia cliente.
class ClientTheme {
  ClientTheme._();

  /// Constrói o [ThemeData] escuro personalizado para o [config] informado.
  static ThemeData buildTheme(ClientConfig config) {
    final branding = config.branding;

    return ThemeData(
      brightness: Brightness.dark,
      primaryColor: branding.primary,
      scaffoldBackgroundColor: branding.background,
      dividerColor: branding.divider,
      colorScheme: ColorScheme.dark(
        primary: branding.primary,
        secondary: branding.accent,
        surface: branding.surface,
        error: branding.error,
        onPrimary: branding.textPrimary,
        onSecondary: branding.textPrimary,
        onSurface: branding.textPrimary,
        onError: branding.textPrimary,
      ),
      appBarTheme: AppBarTheme(
        backgroundColor: branding.primary,
        elevation: 0,
        centerTitle: true,
        iconTheme: IconThemeData(color: branding.textPrimary),
        titleTextStyle: TextStyle(
          color: branding.textPrimary,
          fontSize: 20,
          fontWeight: FontWeight.w600,
        ),
      ),
      textTheme: TextTheme(
        displayLarge: TextStyle(
          color: branding.textPrimary,
          fontSize: 32,
          fontWeight: FontWeight.bold,
        ),
        displayMedium: TextStyle(
          color: branding.textPrimary,
          fontSize: 24,
          fontWeight: FontWeight.bold,
        ),
        bodyLarge: TextStyle(
          color: branding.textPrimary,
          fontSize: 16,
        ),
        bodyMedium: TextStyle(
          color: branding.textSecondary,
          fontSize: 14,
        ),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: branding.surface,
          foregroundColor: branding.textPrimary,
          elevation: 0,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(8),
            side: BorderSide(color: branding.divider),
          ),
          padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 24),
        ),
      ),
      cardTheme: CardTheme(
        color: branding.surface,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(color: branding.divider),
        ),
      ),
      dividerTheme: DividerThemeData(
        color: branding.divider,
        thickness: 1,
        space: 1,
      ),
    );
  }
}
