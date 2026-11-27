import 'package:flutter_test/flutter_test.dart';

import 'package:vaquinha_bet/core/imagekit_config.dart';
import 'package:vaquinha_bet/core/local_dev_mode.dart';

void main() {
  group('LocalDevConfig', () {
    test('dev mode is enabled in debug', () {
      // kDebugMode is true in test environment
      expect(LocalDevConfig.enabled, isTrue);
    });

    test('dev owner uid is non-empty', () {
      expect(LocalDevConfig.devOwnerUid, isNotEmpty);
    });

    test('dev store code matches 8-char pattern', () {
      expect(
        LocalDevConfig.devStoreCode,
        matches(RegExp(r'^[A-Z0-9]{8}$')),
      );
    });

    test('dev whatsapp is in international format', () {
      expect(LocalDevConfig.devWhatsapp, startsWith('+'));
    });
  });

  group('ImageKitConfig', () {
    test('customAuthEndpoint is null by default (no credentials exposed)', () {
      expect(ImageKitConfig.customAuthEndpoint, isNull);
    });

    test('maxFileSize is 10 MB', () {
      expect(ImageKitConfig.maxFileSize, 10 * 1024 * 1024);
    });

    test('productsFolder starts with slash', () {
      expect(ImageKitConfig.productsFolder, startsWith('/'));
    });
  });
}
