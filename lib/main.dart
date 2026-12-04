import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'firebase_options.dart';
import 'config/client_config.dart';
import 'core/app_identity.dart';
import 'core/local_dev_mode.dart';
import 'core/theme/app_theme.dart';
import 'screens/barbershop_landing_screen.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();

  ClientConfig.setCurrent(ClientConfig.fromEnvironment());

  await Firebase.initializeApp(
    options: DefaultFirebaseOptions.currentPlatform,
  );

  // Emulador Android enxerga a máquina host via 10.0.2.2; Cloud Functions operam na região southamerica-east1.
  if (LocalDevConfig.useFirebaseEmulators) {
    try {
      final host = defaultTargetPlatform == TargetPlatform.android && !kIsWeb
          ? '10.0.2.2'
          : LocalDevConfig.defaultHost;
      FirebaseAuth.instance.useAuthEmulator(host, LocalDevConfig.authPort);
      FirebaseFirestore.instance
          .useFirestoreEmulator(host, LocalDevConfig.firestorePort);
      FirebaseFunctions.instanceFor(region: 'southamerica-east1')
          .useFunctionsEmulator(host, LocalDevConfig.functionsPort);
      if (kDebugMode) {
        debugPrint(
          '[Firebase Emulators] Conectado: Auth (${LocalDevConfig.authPort}), Firestore (${LocalDevConfig.firestorePort}), Functions (${LocalDevConfig.functionsPort}) em $host',
        );
      }
    } catch (e) {
      if (kDebugMode) {
        debugPrint('[Firebase Emulators] Aviso ao configurar emuladores: $e');
      }
    }
  } else if (kDebugMode) {
    debugPrint(
      '[Firebase] Conectado diretamente ao projeto de produção (Blaze).',
    );
  }

  runApp(const StoreApp());
}

class StoreApp extends StatelessWidget {
  const StoreApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: AppIdentity.appName,
      debugShowCheckedModeBanner: false,
      theme: AppTheme.darkTheme,
      home: const BarbershopLandingScreen(),
    );
  }
}
