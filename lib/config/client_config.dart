import 'dart:convert';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';
import '../models/barbershop_info.dart';

/// Utilitário para conversão segura de cores hexadecimais para [Color].
/// Suporta formatos: `#RGB`, `#RRGGBB`, `#AARRGGBB`, `RRGGBB` e `0x...`.
Color parseHexColor(dynamic value, Color fallback) {
  if (value == null) return fallback;
  var hex = value.toString().trim();
  if (hex.isEmpty) return fallback;

  if (hex.startsWith('#')) {
    hex = hex.substring(1);
  } else if (hex.startsWith('0x') || hex.startsWith('0X')) {
    hex = hex.substring(2);
  }

  // Expande shorthand #RGB para #RRGGBB
  if (hex.length == 3) {
    hex = hex.split('').map((c) => '$c$c').join();
  }

  // Se tem 6 caracteres, adiciona canal alfa (FF)
  if (hex.length == 6) {
    hex = 'FF$hex';
  }

  if (hex.length != 8) return fallback;

  final intVal = int.tryParse(hex, radix: 16);
  if (intVal == null) return fallback;
  return Color(intVal);
}

/// Identidade visual, logotipo e paleta de cores de uma barbearia.
class ClientBranding {
  const ClientBranding({
    this.logoUrl,
    required this.bannerUrl,
    required this.primary,
    required this.surface,
    required this.background,
    required this.secondary,
    required this.accent,
    required this.textPrimary,
    required this.textSecondary,
    required this.divider,
    required this.error,
  });

  final String? logoUrl;
  final String bannerUrl;
  final Color primary;
  final Color surface;
  final Color background;
  final Color secondary;
  final Color accent;
  final Color textPrimary;
  final Color textSecondary;
  final Color divider;
  final Color error;

  factory ClientBranding.fromMap(Map<String, dynamic>? map, {ClientBranding? fallback}) {
    final fb = fallback ?? ClientConfig.imperial.branding;
    if (map == null) return fb;

    return ClientBranding(
      logoUrl: map['logoUrl'] as String?,
      bannerUrl: (map['bannerUrl'] as String?)?.trim().isNotEmpty == true
          ? (map['bannerUrl'] as String).trim()
          : fb.bannerUrl,
      primary: parseHexColor(map['primaryColor'], fb.primary),
      surface: parseHexColor(map['surfaceColor'], fb.surface),
      background: parseHexColor(map['backgroundColor'], fb.background),
      secondary: parseHexColor(map['secondaryColor'], fb.secondary),
      accent: parseHexColor(map['accentColor'], fb.accent),
      textPrimary: parseHexColor(map['textPrimaryColor'], fb.textPrimary),
      textSecondary: parseHexColor(map['textSecondaryColor'], fb.textSecondary),
      divider: parseHexColor(map['dividerColor'], fb.divider),
      error: parseHexColor(map['errorColor'], fb.error),
    );
  }
}

/// Informações públicas de contato e localização de uma barbearia.
class ClientContact {
  const ClientContact({
    required this.headline,
    required this.whatsapp,
    required this.phone,
    required this.instagram,
    required this.instagramUrl,
    required this.address,
    required this.city,
    required this.openHoursText,
    required this.depositPercentage,
  });

  final String headline;
  final String whatsapp;
  final String phone;
  final String instagram;
  final String instagramUrl;
  final String address;
  final String city;
  final String openHoursText;
  final double depositPercentage;

  factory ClientContact.fromMap(Map<String, dynamic>? map, {ClientContact? fallback}) {
    final fb = fallback ?? ClientConfig.imperial.contact;
    if (map == null) return fb;

    return ClientContact(
      headline: (map['headline'] as String?)?.trim().isNotEmpty == true
          ? (map['headline'] as String).trim()
          : fb.headline,
      whatsapp: (map['whatsapp'] as String?)?.trim().isNotEmpty == true
          ? (map['whatsapp'] as String).trim()
          : fb.whatsapp,
      phone: (map['phone'] as String?)?.trim().isNotEmpty == true
          ? (map['phone'] as String).trim()
          : fb.phone,
      instagram: (map['instagram'] as String?)?.trim().isNotEmpty == true
          ? (map['instagram'] as String).trim()
          : fb.instagram,
      instagramUrl: (map['instagramUrl'] as String?)?.trim().isNotEmpty == true
          ? (map['instagramUrl'] as String).trim()
          : fb.instagramUrl,
      address: (map['address'] as String?)?.trim().isNotEmpty == true
          ? (map['address'] as String).trim()
          : fb.address,
      city: (map['city'] as String?)?.trim().isNotEmpty == true
          ? (map['city'] as String).trim()
          : fb.city,
      openHoursText: (map['openHoursText'] as String?)?.trim().isNotEmpty == true
          ? (map['openHoursText'] as String).trim()
          : fb.openHoursText,
      depositPercentage: (map['depositPercentage'] as num?)?.toDouble() ?? fb.depositPercentage,
    );
  }
}

/// Parâmetros públicos de inicialização do Firebase para o cliente.
/// ATENÇÃO: Contém exclusivamente chaves públicas de cliente (API Key, Project ID, App ID).
/// Chaves secretas (Mercado Pago, senhas, tokens privados) nunca devem ser colocadas aqui.
class ClientFirebaseConfig {
  const ClientFirebaseConfig({
    required this.projectId,
    required this.authDomain,
    required this.storageBucket,
    required this.messagingSenderId,
    required this.measurementId,
    required this.webApiKey,
    required this.webAppId,
    this.androidAppId = '',
    this.webRecaptchaSiteKey = '',
  });

  final String projectId;
  final String authDomain;
  final String storageBucket;
  final String messagingSenderId;
  final String measurementId;
  final String webApiKey;
  final String webAppId;
  final String androidAppId;
  final String webRecaptchaSiteKey;

  FirebaseOptions toFirebaseOptionsWeb() {
    return FirebaseOptions(
      apiKey: webApiKey,
      appId: webAppId,
      messagingSenderId: messagingSenderId,
      projectId: projectId,
      authDomain: authDomain,
      storageBucket: storageBucket,
      measurementId: measurementId.isNotEmpty ? measurementId : null,
    );
  }

  FirebaseOptions toFirebaseOptionsAndroid() {
    return FirebaseOptions(
      apiKey: webApiKey,
      appId: androidAppId.isNotEmpty ? androidAppId : webAppId,
      messagingSenderId: messagingSenderId,
      projectId: projectId,
      storageBucket: storageBucket,
    );
  }

  factory ClientFirebaseConfig.fromMap(
    Map<String, dynamic>? map, {
    ClientFirebaseConfig? fallback,
  }) {
    final fb = fallback ?? ClientConfig.imperial.firebase;
    if (map == null) return fb;

    return ClientFirebaseConfig(
      projectId: (map['projectId'] as String?)?.trim().isNotEmpty == true
          ? (map['projectId'] as String).trim()
          : fb.projectId,
      authDomain: (map['authDomain'] as String?)?.trim().isNotEmpty == true
          ? (map['authDomain'] as String).trim()
          : fb.authDomain,
      storageBucket: (map['storageBucket'] as String?)?.trim().isNotEmpty == true
          ? (map['storageBucket'] as String).trim()
          : fb.storageBucket,
      messagingSenderId: (map['messagingSenderId'] as String?)?.trim().isNotEmpty == true
          ? (map['messagingSenderId'] as String).trim()
          : fb.messagingSenderId,
      measurementId: (map['measurementId'] as String?)?.trim().isNotEmpty == true
          ? (map['measurementId'] as String).trim()
          : fb.measurementId,
      webApiKey: (map['webApiKey'] as String?)?.trim().isNotEmpty == true
          ? (map['webApiKey'] as String).trim()
          : fb.webApiKey,
      webAppId: (map['webAppId'] as String?)?.trim().isNotEmpty == true
          ? (map['webAppId'] as String).trim()
          : fb.webAppId,
      androidAppId: (map['androidAppId'] as String?)?.trim() ?? fb.androidAppId,
      webRecaptchaSiteKey:
          (map['webRecaptchaSiteKey'] as String?)?.trim() ?? fb.webRecaptchaSiteKey,
    );
  }
}

/// Configuração White-Label de uma barbearia cliente.
///
/// Permite carregar todas as definições visuais, textos de contato, metadados
/// de aplicativo e parâmetros públicos do Firebase de forma independente por cliente,
/// mantendo uma única base de código Flutter.
class ClientConfig {
  const ClientConfig({
    required this.clientId,
    required this.companyName,
    required this.tradeName,
    required this.appName,
    required this.appIdAndroid,
    required this.branding,
    required this.contact,
    required this.firebase,
  });

  final String clientId;
  final String companyName;
  final String tradeName;
  final String appName;
  final String appIdAndroid;
  final ClientBranding branding;
  final ClientContact contact;
  final ClientFirebaseConfig firebase;

  /// Converte para o modelo [BarbershopInfo] consumido pelas telas do app.
  BarbershopInfo get barbershopInfo => BarbershopInfo(
        name: tradeName,
        headline: contact.headline,
        logoUrl: branding.logoUrl,
        bannerUrl: branding.bannerUrl,
        whatsapp: contact.whatsapp,
        instagram: contact.instagram,
        instagramUrl: contact.instagramUrl,
        address: contact.address,
        city: contact.city,
        phone: contact.phone,
        openHoursText: contact.openHoursText,
        depositPercentage: contact.depositPercentage,
      );

  /// Configuração padrão embutida da cliente piloto: **Barbearia Imperial**.
  /// Preserva a identidade visual: `#000000` (primária), `#1E1E1E` (superfície),
  /// `#121212` (fundo) e `#D4AF37` (dourado destaque).
  static const ClientConfig imperial = ClientConfig(
    clientId: 'barbearia-imperial',
    companyName: 'Barbearia Imperial Serviços de Beleza Ltda',
    tradeName: 'Barbearia Imperial',
    appName: 'Barbearia Imperial',
    appIdAndroid: 'com.demostracaoapp.barber.imperial',
    branding: ClientBranding(
      logoUrl: null,
      bannerUrl:
          'https://images.unsplash.com/photo-1503951914875-452162b0f3f1?auto=format&fit=crop&w=1920&q=80',
      primary: Color(0xFF000000),
      surface: Color(0xFF1E1E1E),
      background: Color(0xFF121212),
      secondary: Color(0xFF9E9E9E),
      accent: Color(0xFFD4AF37),
      textPrimary: Color(0xFFFFFFFF),
      textSecondary: Color(0xFFB3B3B3),
      divider: Color(0xFF2C2C2C),
      error: Color(0xFFCF6679),
    ),
    contact: ClientContact(
      headline: 'Tradição, estilo e o melhor atendimento para você',
      whatsapp: '+5511999999999',
      phone: '(11) 99999-9999',
      instagram: '@barbearia.imperial',
      instagramUrl: 'https://instagram.com',
      address: 'Rua dos Barbeiros, 120 - Centro',
      city: 'São Paulo - SP',
      openHoursText: 'Segunda a Sábado: 09:00 às 19:00',
      depositPercentage: 0.30,
    ),
    firebase: ClientFirebaseConfig(
      projectId: 'mvp-v-9f700',
      authDomain: 'mvp-v-9f700.firebaseapp.com',
      storageBucket: 'mvp-v-9f700.firebasestorage.app',
      messagingSenderId: '995164304709',
      measurementId: 'G-GKX303ETNV',
      webApiKey: String.fromEnvironment('CLIENT_FIREBASE_WEB_API_KEY'),
      webAppId: '1:995164304709:web:1e3b62e9e32f24e562fa2c',
      androidAppId: '',
      webRecaptchaSiteKey: '',
    ),
  );

  /// Instância ativa atual no ciclo de vida da aplicação.
  static ClientConfig _current = imperial;

  /// Retorna a configuração do cliente atualmente ativa no app.
  static ClientConfig get current => _current;

  /// Define a configuração ativa (útil para inicialização com JSON ou troca em testes).
  static void setCurrent(ClientConfig config) {
    _current = config;
  }

  /// Restaura a configuração padrão (Barbearia Imperial) em suítes de teste.
  @visibleForTesting
  static void resetToDefault() {
    _current = imperial;
  }

  /// Cria um [ClientConfig] a partir de um [Map], aplicando fallbacks seguros
  /// da Barbearia Imperial para quaisquer campos nulos ou omitidos.
  factory ClientConfig.fromMap(Map<String, dynamic> map) {
    return ClientConfig(
      clientId: (map['clientId'] as String?)?.trim().isNotEmpty == true
          ? (map['clientId'] as String).trim()
          : imperial.clientId,
      companyName: (map['companyName'] as String?)?.trim().isNotEmpty == true
          ? (map['companyName'] as String).trim()
          : imperial.companyName,
      tradeName: (map['tradeName'] as String?)?.trim().isNotEmpty == true
          ? (map['tradeName'] as String).trim()
          : imperial.tradeName,
      appName: (map['appName'] as String?)?.trim().isNotEmpty == true
          ? (map['appName'] as String).trim()
          : imperial.appName,
      appIdAndroid: (map['appIdAndroid'] as String?)?.trim().isNotEmpty == true
          ? (map['appIdAndroid'] as String).trim()
          : imperial.appIdAndroid,
      branding: ClientBranding.fromMap(
        map['branding'] as Map<String, dynamic>?,
        fallback: imperial.branding,
      ),
      contact: ClientContact.fromMap(
        map['contact'] as Map<String, dynamic>?,
        fallback: imperial.contact,
      ),
      firebase: ClientFirebaseConfig.fromMap(
        map['firebase'] as Map<String, dynamic>?,
        fallback: imperial.firebase,
      ),
    );
  }

  /// Carrega a configuração a partir de uma string JSON formatada.
  factory ClientConfig.fromJsonString(String jsonString) {
    final dynamic decoded = jsonDecode(jsonString);
    if (decoded is! Map<String, dynamic>) {
      throw const FormatException('O JSON de configuração deve ser um objeto Map.');
    }
    return ClientConfig.fromMap(decoded);
  }

  /// Resolve a configuração a partir de `--dart-define` injetados em tempo de compilação.
  /// Caso nenhuma variável seja especificada, retorna a configuração piloto [imperial].
  static ClientConfig fromEnvironment() {
    const rawJson = String.fromEnvironment('CLIENT_CONFIG_JSON');
    if (rawJson.isNotEmpty) {
      try {
        return ClientConfig.fromJsonString(rawJson);
      } catch (e) {
        debugPrint('[ClientConfig] Falha ao processar CLIENT_CONFIG_JSON: $e. Usando Imperial.');
      }
    }

    const clientId = String.fromEnvironment('CLIENT_ID');
    const companyName = String.fromEnvironment('CLIENT_COMPANY_NAME');
    const tradeName = String.fromEnvironment('CLIENT_TRADE_NAME');
    const appName = String.fromEnvironment('CLIENT_APP_NAME');
    const androidAppId = String.fromEnvironment('CLIENT_ANDROID_APP_ID');

    const primaryColor = String.fromEnvironment('CLIENT_PRIMARY_COLOR');
    const surfaceColor = String.fromEnvironment('CLIENT_SURFACE_COLOR');
    const backgroundColor = String.fromEnvironment('CLIENT_BACKGROUND_COLOR');
    const secondaryColor = String.fromEnvironment('CLIENT_SECONDARY_COLOR');
    const accentColor = String.fromEnvironment('CLIENT_ACCENT_COLOR');
    const textPrimaryColor = String.fromEnvironment('CLIENT_TEXT_PRIMARY_COLOR');
    const textSecondaryColor = String.fromEnvironment('CLIENT_TEXT_SECONDARY_COLOR');
    const dividerColor = String.fromEnvironment('CLIENT_DIVIDER_COLOR');
    const errorColor = String.fromEnvironment('CLIENT_ERROR_COLOR');
    const bannerUrl = String.fromEnvironment('CLIENT_BANNER_URL');

    const headline = String.fromEnvironment('CLIENT_HEADLINE');
    const whatsapp = String.fromEnvironment('CLIENT_WHATSAPP');
    const phone = String.fromEnvironment('CLIENT_PHONE');
    const instagram = String.fromEnvironment('CLIENT_INSTAGRAM');
    const instagramUrl = String.fromEnvironment('CLIENT_INSTAGRAM_URL');
    const address = String.fromEnvironment('CLIENT_ADDRESS');
    const city = String.fromEnvironment('CLIENT_CITY');
    const openHours = String.fromEnvironment('CLIENT_OPEN_HOURS');
    const rawDeposit = String.fromEnvironment('CLIENT_DEPOSIT_PERCENTAGE');

    const fbProjectId = String.fromEnvironment('CLIENT_FIREBASE_PROJECT_ID');
    const fbAuthDomain = String.fromEnvironment('CLIENT_FIREBASE_AUTH_DOMAIN');
    const fbStorageBucket = String.fromEnvironment('CLIENT_FIREBASE_STORAGE_BUCKET');
    const fbMessagingSenderId = String.fromEnvironment('CLIENT_FIREBASE_MESSAGING_SENDER_ID');
    const fbMeasurementId = String.fromEnvironment('CLIENT_FIREBASE_MEASUREMENT_ID');
    const fbWebApiKey = String.fromEnvironment('CLIENT_FIREBASE_WEB_API_KEY');
    const fbWebAppId = String.fromEnvironment('CLIENT_FIREBASE_WEB_APP_ID');
    const fbAndroidAppId = String.fromEnvironment('CLIENT_FIREBASE_ANDROID_APP_ID');
    const fbRecaptchaKey = String.fromEnvironment('CLIENT_FIREBASE_RECAPTCHA_KEY');

    if (clientId.isEmpty && appName.isEmpty && tradeName.isEmpty) {
      return imperial;
    }

    final deposit = double.tryParse(rawDeposit) ?? imperial.contact.depositPercentage;

    return ClientConfig(
      clientId: clientId.isNotEmpty ? clientId : imperial.clientId,
      companyName: companyName.isNotEmpty ? companyName : imperial.companyName,
      tradeName: tradeName.isNotEmpty ? tradeName : imperial.tradeName,
      appName: appName.isNotEmpty ? appName : imperial.appName,
      appIdAndroid: androidAppId.isNotEmpty ? androidAppId : imperial.appIdAndroid,
      branding: ClientBranding(
        logoUrl: imperial.branding.logoUrl,
        bannerUrl: bannerUrl.isNotEmpty ? bannerUrl : imperial.branding.bannerUrl,
        primary: parseHexColor(primaryColor, imperial.branding.primary),
        surface: parseHexColor(surfaceColor, imperial.branding.surface),
        background: parseHexColor(backgroundColor, imperial.branding.background),
        secondary: parseHexColor(secondaryColor, imperial.branding.secondary),
        accent: parseHexColor(accentColor, imperial.branding.accent),
        textPrimary: parseHexColor(textPrimaryColor, imperial.branding.textPrimary),
        textSecondary: parseHexColor(textSecondaryColor, imperial.branding.textSecondary),
        divider: parseHexColor(dividerColor, imperial.branding.divider),
        error: parseHexColor(errorColor, imperial.branding.error),
      ),
      contact: ClientContact(
        headline: headline.isNotEmpty ? headline : imperial.contact.headline,
        whatsapp: whatsapp.isNotEmpty ? whatsapp : imperial.contact.whatsapp,
        phone: phone.isNotEmpty ? phone : imperial.contact.phone,
        instagram: instagram.isNotEmpty ? instagram : imperial.contact.instagram,
        instagramUrl: instagramUrl.isNotEmpty ? instagramUrl : imperial.contact.instagramUrl,
        address: address.isNotEmpty ? address : imperial.contact.address,
        city: city.isNotEmpty ? city : imperial.contact.city,
        openHoursText: openHours.isNotEmpty ? openHours : imperial.contact.openHoursText,
        depositPercentage: deposit,
      ),
      firebase: ClientFirebaseConfig(
        projectId: fbProjectId.isNotEmpty ? fbProjectId : imperial.firebase.projectId,
        authDomain: fbAuthDomain.isNotEmpty ? fbAuthDomain : imperial.firebase.authDomain,
        storageBucket: fbStorageBucket.isNotEmpty ? fbStorageBucket : imperial.firebase.storageBucket,
        messagingSenderId: fbMessagingSenderId.isNotEmpty ? fbMessagingSenderId : imperial.firebase.messagingSenderId,
        measurementId: fbMeasurementId.isNotEmpty ? fbMeasurementId : imperial.firebase.measurementId,
        webApiKey: fbWebApiKey.isNotEmpty ? fbWebApiKey : imperial.firebase.webApiKey,
        webAppId: fbWebAppId.isNotEmpty ? fbWebAppId : imperial.firebase.webAppId,
        androidAppId: fbAndroidAppId.isNotEmpty ? fbAndroidAppId : imperial.firebase.androidAppId,
        webRecaptchaSiteKey: fbRecaptchaKey.isNotEmpty ? fbRecaptchaKey : imperial.firebase.webRecaptchaSiteKey,
      ),
    );
  }
}
