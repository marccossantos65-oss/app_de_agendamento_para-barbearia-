import 'package:flutter/material.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';

import '../models/store_access.dart';
import '../services/google_auth_service.dart';
import 'admin/barbershop_admin_dashboard_screen.dart';

class AuthenticatedScreen extends StatelessWidget {
  const AuthenticatedScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final user = FirebaseAuth.instance.currentUser;

    return FutureBuilder<_AuthenticatedSession>(
      future: user == null
          ? Future<_AuthenticatedSession>.error(
              StateError('Nenhum usuário autenticado encontrado.'),
            )
          : _loadSession(user),
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const Scaffold(
            backgroundColor: Color(0xFF121212),
            body: Center(
              child: CircularProgressIndicator(color: Color(0xFFD4AF37)),
            ),
          );
        }

        if (snapshot.hasError) {
          return _AuthenticatedScaffold(
            child: _AccessMessage(
              icon: Icons.error_outline,
              title: 'Erro de Verificação',
              message:
                  'Não foi possível verificar suas permissões: ${snapshot.error}',
            ),
          );
        }

        final session = snapshot.data;
        if (session == null || !session.canAccessAdminPanel) {
          return _AuthenticatedScaffold(
            child: _AccessMessage(
              icon: Icons.lock_outline,
              title: 'Acesso Negado',
              message:
                  'O e-mail "${user?.email ?? 'usuário'}" não possui permissão de administrador para acessar o painel desta barbearia.',
            ),
          );
        }

        // Usuário autorizado: abre o Painel Administrativo da Barbearia
        return BarbershopAdminDashboardScreen(access: session.access);
      },
    );
  }
}

Future<_AuthenticatedSession> _loadSession(User user) async {
  // 1. Verifica Custom Claims (proprietário ou staff no Firebase Auth)
  final access = await StoreAccess.forUser(user, forceRefresh: true);
  if (access.isOwner || access.canAccessAdminPanel) {
    return _AuthenticatedSession(access: access, isCustomer: false);
  }

  // 2. Verifica se o e-mail ou UID está registrado na coleção 'admins' do Firestore
  try {
    final email = user.email?.trim().toLowerCase();
    if (email != null && email.isNotEmpty) {
      final adminDocByEmail = await FirebaseFirestore.instance
          .collection('admins')
          .doc(email)
          .get();
      if (adminDocByEmail.exists) {
        return _AuthenticatedSession(
          access: StoreAccess.owner,
          isCustomer: false,
        );
      }
    }

    final adminDocByUid = await FirebaseFirestore.instance
        .collection('admins')
        .doc(user.uid)
        .get();
    if (adminDocByUid.exists) {
      return _AuthenticatedSession(
        access: StoreAccess.owner,
        isCustomer: false,
      );
    }
  } catch (e) {
    debugPrint('[AuthenticatedScreen] Erro ao consultar coleção admins: $e');
  }

  // 3. Verifica funcionários ativos em barber_employees
  try {
    final empDoc = await FirebaseFirestore.instance
        .collection('barber_employees')
        .doc(user.uid)
        .get();
    if (empDoc.exists && empDoc.data()?['status'] == 'active') {
      final permsRaw = empDoc.data()?['permissions'];
      final permsList = permsRaw is List
          ? permsRaw.map((e) => e.toString()).toList()
          : <String>[];
      final empAccess = StoreAccess.fromClaims({
        'employee': true,
        'permissions': permsList,
        'storeCode': empDoc.data()?['storeCode'],
      });
      if (empAccess.canAccessAdminPanel) {
        return _AuthenticatedSession(access: empAccess, isCustomer: false);
      }
    }
  } catch (e) {
    debugPrint('[AuthenticatedScreen] Erro ao consultar barber_employees: $e');
  }

  return const _AuthenticatedSession(
    access: StoreAccess.unknown,
    isCustomer: true,
  );
}

class _AuthenticatedSession {
  const _AuthenticatedSession({required this.access, required this.isCustomer});

  final StoreAccess access;
  final bool isCustomer;

  bool get canAccessAdminPanel => !isCustomer && access.canAccessAdminPanel;
}

class _AuthenticatedScaffold extends StatelessWidget {
  const _AuthenticatedScaffold({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF121212),
      appBar: AppBar(
        title: const Text('Painel Administrativo'),
        backgroundColor: Colors.black,
        elevation: 0,
        actions: [
          IconButton(
            icon: const Icon(Icons.logout),
            tooltip: 'Sair da Conta',
            onPressed: () async => GoogleAuthService.signOut(),
          ),
        ],
      ),
      body: child,
    );
  }
}

class _AccessMessage extends StatelessWidget {
  const _AccessMessage({
    required this.icon,
    required this.title,
    required this.message,
  });

  final IconData icon;
  final String title;
  final String message;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: Colors.red.withOpacity(0.1),
                  shape: BoxShape.circle,
                ),
                child: Icon(icon, size: 64, color: Colors.redAccent),
              ),
              const SizedBox(height: 20),
              Text(
                title,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 20,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 12),
              Text(
                message,
                textAlign: TextAlign.center,
                style: const TextStyle(color: Colors.white70, fontSize: 14),
              ),
              const SizedBox(height: 24),
              ElevatedButton.icon(
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFFD4AF37),
                  foregroundColor: Colors.black,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 24,
                    vertical: 12,
                  ),
                ),
                onPressed: () async => GoogleAuthService.signOut(),
                icon: const Icon(Icons.logout),
                label: const Text('Trocar de Conta Google'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
