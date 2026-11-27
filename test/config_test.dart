import 'package:flutter_test/flutter_test.dart';
import 'package:vaquinha_bet/core/local_dev_mode.dart';

void main() {
  group('LocalDevConfig', () {
    test('dev mode is enabled in debug', () {
      expect(LocalDevConfig.enabled, isTrue);
    });

    test('emulator ports match firebase.json standard ports', () {
      expect(LocalDevConfig.useFirebaseEmulators, isTrue);
      expect(LocalDevConfig.defaultHost, 'localhost');
      expect(LocalDevConfig.authPort, 9099);
      expect(LocalDevConfig.firestorePort, 8080);
      expect(LocalDevConfig.functionsPort, 5001);
    });
  });
}
