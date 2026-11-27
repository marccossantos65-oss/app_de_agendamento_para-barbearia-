import 'package:flutter/material.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';

import '../models/store_access.dart';
import 'customer_store_entry_screen.dart';
import 'seller_access_screen.dart';
import 'seller_dashboard_screen.dart';

class AuthenticatedScreen extends StatelessWidget {
  const AuthenticatedScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final user = FirebaseAuth.instance.currentUser;

    return FutureBuilder<_AuthenticatedSession>(
      future: user == null
          ? Future<_AuthenticatedSession>.error(
              StateError('Usuário autenticado não encontrado.'),
            )
          : _loadSession(user),
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const Scaffold(
            body: Center(child: CircularProgressIndicator()),
          );
        }

        if (snapshot.hasError) {
          return const _AuthenticatedScaffold(
            child: _AccessMessage(
              icon: Icons.error_outline,
              message:
                  'Não foi possível verificar seu acesso. Tente novamente mais tarde.',
            ),
          );
        }

        final session = snapshot.data!;
        if (session.access.role == StoreRole.owner ||
            session.access.role == StoreRole.employee) {
          return SellerDashboardScreen(
            access: session.access,
            onLogout: () => FirebaseAuth.instance.signOut(),
          );
        }

        // The Firestore `customer` value keeps the existing non-admin customer
        // route. It is never accepted as seller/owner authorization.
        if (session.isCustomer) {
          return const _AuthenticatedScaffold(
            child: CustomerStoreCodeEntry(showOrderHistory: true),
          );
        }

        return _AuthenticatedScaffold(
          child: _AccessMessage(
            icon: Icons.info_outline,
            message: 'Acesso ainda não configurado para esta conta.',
            action: ElevatedButton.icon(
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => const SellerAccessScreen(),
                ),
              ),
              icon: const Icon(Icons.verified_user_outlined),
              label: const Text('Ativar loja como proprietário'),
            ),
          ),
        );
      },
    );
  }
}

Future<_AuthenticatedSession> _loadSession(User user) async {
  final access = await StoreAccess.forUser(user);
  if (access.role == StoreRole.owner || access.role == StoreRole.employee) {
    return _AuthenticatedSession(access: access, isCustomer: false);
  }

  final userDocument =
      await FirebaseFirestore.instance.collection('users').doc(user.uid).get();
  return _AuthenticatedSession(
    access: StoreAccess.unknown,
    isCustomer:
        userDocument.exists && userDocument.data()?['role'] == 'customer',
  );
}

class _AuthenticatedSession {
  const _AuthenticatedSession({required this.access, required this.isCustomer});

  final StoreAccess access;
  final bool isCustomer;
}

class _AuthenticatedScaffold extends StatelessWidget {
  const _AuthenticatedScaffold({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Autenticação'),
        actions: [
          IconButton(
            icon: const Icon(Icons.logout),
            onPressed: () async => FirebaseAuth.instance.signOut(),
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
    required this.message,
    this.action,
  });

  final IconData icon;
  final String message;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 64),
            const SizedBox(height: 20),
            Text(
              message,
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodyLarge,
            ),
            if (action != null) ...[
              const SizedBox(height: 24),
              action!,
            ],
          ],
        ),
      ),
    );
  }
}
