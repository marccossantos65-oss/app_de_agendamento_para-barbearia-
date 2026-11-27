import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vaquinha_bet/config/client_config.dart';
import 'package:vaquinha_bet/config/client_theme.dart';
import 'package:vaquinha_bet/core/app_identity.dart';
import 'package:vaquinha_bet/core/theme/app_colors.dart';
import 'package:vaquinha_bet/core/theme/app_theme.dart';

void main() {
  setUp(() {
    // Garante que os testes comecem com a configuração padrão
    ClientConfig.resetToDefault();
  });

  tearDown(() {
    ClientConfig.resetToDefault();
  });

  group('1. Parse de Cores Hexadecimais (parseHexColor)', () {
    test('converte corretamente formatos #RRGGBB, #RGB, 0xRRGGBB e RRGGBB', () {
      const fallback = Color(0xFF112233);

      expect(parseHexColor('#D4AF37', fallback), equals(const Color(0xFFD4AF37)));
      expect(parseHexColor('D4AF37', fallback), equals(const Color(0xFFD4AF37)));
      expect(parseHexColor('0xD4AF37', fallback), equals(const Color(0xFFD4AF37)));
      expect(parseHexColor('#000', fallback), equals(const Color(0xFF000000)));
      expect(parseHexColor('#FFF', fallback), equals(const Color(0xFFFFFFFF)));
      expect(parseHexColor('#80D4AF37', fallback), equals(const Color(0x80D4AF37)));
    });

    test('retorna fallback para valores nulos, vazios ou inválidos', () {
      const fallback = Color(0xFFD4AF37);

      expect(parseHexColor(null, fallback), equals(fallback));
      expect(parseHexColor('', fallback), equals(fallback));
      expect(parseHexColor('    ', fallback), equals(fallback));
      expect(parseHexColor('#invalido', fallback), equals(fallback));
      expect(parseHexColor('12345', fallback), equals(fallback)); // tamanho inválido
    });
  });

  group('2. Validação dos Arquivos JSON de Configuração', () {
    test('config/clients/barbearia_imperial.json é válido e preserva a identidade atual', () {
      final file = File('config/clients/barbearia_imperial.json');
      expect(file.existsSync(), isTrue, reason: 'Arquivo barbearia_imperial.json deve existir');

      final content = file.readAsStringSync();
      final config = ClientConfig.fromJsonString(content);

      expect(config.clientId, equals('barbearia-imperial'));
      expect(config.appName, equals('Barbearia Imperial'));
      expect(config.tradeName, equals('Barbearia Imperial'));
      expect(config.appIdAndroid, equals('com.demostracaoapp.barber.imperial'));

      // Cores obrigatórias: preto (#000000), cinza escuro (#1E1E1E / #121212) e dourado (#D4AF37)
      expect(config.branding.primary, equals(const Color(0xFF000000)));
      expect(config.branding.surface, equals(const Color(0xFF1E1E1E)));
      expect(config.branding.background, equals(const Color(0xFF121212)));
      expect(config.branding.accent, equals(const Color(0xFFD4AF37)));
      expect(config.branding.textPrimary, equals(const Color(0xFFFFFFFF)));

      // Contato e localização
      expect(config.contact.whatsapp, equals('+5511999999999'));
      expect(config.contact.address, contains('Rua dos Barbeiros, 120'));
      expect(config.contact.city, equals('São Paulo - SP'));
      expect(config.contact.depositPercentage, equals(0.30));

      // Parâmetros Firebase públicos
      expect(config.firebase.projectId, equals('mvp-v-9f700'));
      expect(config.firebase.authDomain, equals('mvp-v-9f700.firebaseapp.com'));
      expect(config.firebase.storageBucket, equals('mvp-v-9f700.firebasestorage.app'));
    });

    test('config/clients/_template.json é sintaticamente válido e serve de modelo', () {
      final file = File('config/clients/_template.json');
      expect(file.existsSync(), isTrue, reason: 'Arquivo _template.json deve existir');

      final content = file.readAsStringSync();
      final config = ClientConfig.fromJsonString(content);

      expect(config.clientId, equals('modelo-barbearia'));
      expect(config.appName, equals('Nome do Aplicativo'));
      expect(config.appIdAndroid, startsWith('com.demostracaoapp.barber'));
    });
  });

  group('3. Segurança — Ausência de Segredos Privados no JSON', () {
    test('arquivos JSON não contêm access tokens, segredos de webhook, senhas ou chaves privadas', () {
      final dir = Directory('config/clients');
      final files = dir.listSync().whereType<File>().where((f) => f.path.endsWith('.json'));

      const forbiddenKeys = [
        'access_token',
        'accesstoken',
        'webhook_secret',
        'webhooksecret',
        'client_secret',
        'private_key',
        'secret',
        'password',
      ];

      for (final file in files) {
        final content = file.readAsStringSync().toLowerCase();
        final dynamic json = jsonDecode(content);
        expect(json, isA<Map<String, dynamic>>());

        for (final forbidden in forbiddenKeys) {
          expect(
            content.contains('"$forbidden"'),
            isFalse,
            reason: 'O arquivo ${file.path} contém a chave proibida "$forbidden"!',
          );
        }
      }
    });
  });

  group('4. Integração Dinâmica com AppIdentity, AppColors e AppTheme', () {
    test('AppIdentity e AppColors refletem a configuração ativa de ClientConfig.current', () {
      ClientConfig.setCurrent(ClientConfig.imperial);

      expect(AppIdentity.appName, equals('Barbearia Imperial'));
      expect(AppIdentity.accent, equals(const Color(0xFFD4AF37)));
      expect(AppColors.accent, equals(const Color(0xFFD4AF37)));
      expect(AppColors.primary, equals(const Color(0xFF000000)));
      expect(AppColors.background, equals(const Color(0xFF121212)));
    });

    test('Alternância dinâmica de cliente atualiza tema, nome e cores instantaneamente', () {
      final customClient = ClientConfig.fromMap({
        'clientId': 'barbearia-vintage',
        'appName': 'Barbearia Vintage 1950',
        'tradeName': 'Vintage 1950',
        'branding': {
          'primaryColor': '#1A1A24',
          'accentColor': '#E67E22', // Laranja vintage
          'surfaceColor': '#2C2C38',
          'backgroundColor': '#12121A',
        },
        'contact': {
          'whatsapp': '+5521988887777',
          'address': 'Av. Atlântica, 500',
        },
      });

      ClientConfig.setCurrent(customClient);

      expect(AppIdentity.appName, equals('Barbearia Vintage 1950'));
      expect(AppIdentity.accent, equals(const Color(0xFFE67E22)));
      expect(AppColors.accent, equals(const Color(0xFFE67E22)));
      expect(AppColors.primary, equals(const Color(0xFF1A1A24)));

      // Verifica que o ThemeData gerado utiliza as novas cores
      final theme = AppTheme.darkTheme;
      expect(theme.colorScheme.secondary, equals(const Color(0xFFE67E22)));
      expect(theme.scaffoldBackgroundColor, equals(const Color(0xFF12121A)));

      // BarbershopInfo também é atualizado
      final info = ClientConfig.current.barbershopInfo;
      expect(info.name, equals('Vintage 1950'));
      expect(info.whatsapp, equals('+5521988887777'));
      expect(info.address, equals('Av. Atlântica, 500'));
    });

    test('Tratamento de JSON incompleto ou campos ausentes aplica fallbacks da Barbearia Imperial', () {
      final incomplete = ClientConfig.fromMap({
        'clientId': 'barbearia-parcial',
        'appName': 'Barbearia Parcial',
        // Omitindo branding, contact e firebase
      });

      expect(incomplete.clientId, equals('barbearia-parcial'));
      expect(incomplete.appName, equals('Barbearia Parcial'));
      // Fallbacks preservados
      expect(incomplete.branding.accent, equals(const Color(0xFFD4AF37)));
      expect(incomplete.branding.background, equals(const Color(0xFF121212)));
      expect(incomplete.contact.depositPercentage, equals(0.30));
      expect(incomplete.firebase.projectId, equals('mvp-v-9f700'));
    });
  });

  group('5. ClientTheme Builder', () {
    test('buildTheme constrói ThemeData completo com base nas cores do branding', () {
      final theme = ClientTheme.buildTheme(ClientConfig.imperial);

      expect(theme.brightness, equals(Brightness.dark));
      expect(theme.scaffoldBackgroundColor, equals(const Color(0xFF121212)));
      expect(theme.colorScheme.secondary, equals(const Color(0xFFD4AF37)));
      expect(theme.appBarTheme.backgroundColor, equals(const Color(0xFF000000)));
      expect(theme.dividerColor, equals(const Color(0xFF2C2C2C)));
    });
  });
}
