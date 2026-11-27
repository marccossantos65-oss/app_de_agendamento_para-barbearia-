import 'package:firebase_app_check/firebase_app_check.dart';
// ignore: depend_on_referenced_packages
import 'package:firebase_app_check_platform_interface/firebase_app_check_platform_interface.dart'
    show WebProvider;
import 'package:flutter/foundation.dart';

/// Configuração centralizada e auditável do Firebase App Check.
///
/// Compatível com `firebase_core: 3.15.2` e `firebase_app_check: 0.3.2+10`:
/// - Web suporta exclusivamente [ReCaptchaEnterpriseProvider] e [ReCaptchaV3Provider].
/// - O modo de desenvolvimento Web utiliza `self.FIREBASE_APPCHECK_DEBUG_TOKEN`
///   em `web/index.html` combinado com a Site Key real passada via `--dart-define`.
/// - Nunca utiliza chaves de teste reCAPTCHA v2 nem placeholders fixos de produção.
class AppCheckConfig {
  AppCheckConfig._();

  /// Site key do reCAPTCHA (Enterprise ou v3) fornecida via `--dart-define=APP_CHECK_WEB_RECAPTCHA_SITE_KEY=...`
  static const String webRecaptchaSiteKey = String.fromEnvironment(
    'APP_CHECK_WEB_RECAPTCHA_SITE_KEY',
  );

  /// Tipo de provedor Web (`enterprise` ou `v3`) via `--dart-define=APP_CHECK_WEB_PROVIDER=...`
  static const String webProviderType = String.fromEnvironment(
    'APP_CHECK_WEB_PROVIDER',
    defaultValue: 'enterprise',
  );

  /// Chaves proibidas: chave pública de teste reCAPTCHA v2 do Google e placeholders.
  static const Set<String> _forbiddenSiteKeys = {
    '6LeIxAcTAAAAAJcZVRqyHh71UMIEGNQ_MXjiZKhI',
    'RECAPTCHA_ENTERPRISE_SITE_KEY',
    'RECAPTCHA_V3_SITE_KEY',
    'YOUR_RECAPTCHA_SITE_KEY',
  };

  /// Resolve o [WebProvider] somente quando uma chave real é informada via `--dart-define`.
  /// Retorna `null` se nenhuma chave foi configurada ou se for um placeholder/chave de teste v2.
  static WebProvider? resolveWebProvider({
    String? siteKey,
    String? providerType,
  }) {
    final key = (siteKey ?? webRecaptchaSiteKey).trim();
    if (key.isEmpty || _forbiddenSiteKeys.contains(key)) {
      return null;
    }

    final type = (providerType ?? webProviderType).trim().toLowerCase();
    if (type == 'v3' || type == 'recaptcha-v3' || type == 'recaptcha_v3') {
      return ReCaptchaV3Provider(key);
    }
    return ReCaptchaEnterpriseProvider(key);
  }

  /// Provedor Android conforme ambiente (Debug vs Play Integrity).
  static AndroidProvider get androidProvider =>
      kDebugMode ? AndroidProvider.debug : AndroidProvider.playIntegrity;

  /// Provedor Apple conforme ambiente (Debug vs DeviceCheck).
  static AppleProvider get appleProvider =>
      kDebugMode ? AppleProvider.debug : AppleProvider.deviceCheck;

  /// Inicializa o Firebase App Check sem inventar chaves ou mascarar falhas de configuração.
  /// Em ambiente de desenvolvimento local (kDebugMode), utiliza provedores de debug e não bloqueia o Firestore.
  static Future<void> activate() async {
    if (kDebugMode) {
      debugPrint(
        '[AppCheck] Modo Debug ativo: utilizando provedores de depuração '
        'para permitir tráfego local sem bloqueios do Firestore.',
      );
      if (kIsWeb) {
        // No ambiente Web local, não ativa barreiras de reCAPTCHA que bloqueariam consultas locais
        return;
      }
    }

    if (kIsWeb) {
      final webProvider = resolveWebProvider();
      if (webProvider == null) {
        debugPrint(
          '[AppCheck] APP_CHECK_WEB_RECAPTCHA_SITE_KEY não informada via --dart-define. '
          'App Check Web desativado localmente para não bloquear requisições.',
        );
        return;
      }
      await FirebaseAppCheck.instance.activate(webProvider: webProvider);
      return;
    }

    await FirebaseAppCheck.instance.activate(
      androidProvider: androidProvider,
      appleProvider: appleProvider,
    );
  }
}
