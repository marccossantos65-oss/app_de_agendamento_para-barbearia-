import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

import '../core/theme/app_colors.dart';
import '../models/store_order.dart';
import '../services/customer_order_history_service.dart';

class CustomerOrdersScreen extends StatefulWidget {
  const CustomerOrdersScreen({super.key});

  @override
  State<CustomerOrdersScreen> createState() => _CustomerOrdersScreenState();
}

class _CustomerOrdersScreenState extends State<CustomerOrdersScreen> {
  final _history = CustomerOrderHistoryService();
  Stream<QuerySnapshot<Map<String, dynamic>>>? _orders;
  StreamSubscription<User?>? _authSubscription;
  String? _customerUid;
  String? _error;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _setCustomer(FirebaseAuth.instance.currentUser?.uid);
    _authSubscription = FirebaseAuth.instance.authStateChanges().listen((user) {
      if (!mounted || user?.uid == _customerUid) return;
      _setCustomer(user?.uid);
    });
  }

  void _setCustomer(String? uid) {
    _customerUid = uid;
    _orders = null;
    _error = null;
    _loading = uid != null;
    if (mounted) setState(() {});
    if (uid != null) _prepareHistory(uid);
  }

  Future<void> _prepareHistory(String uid) async {
    if (mounted && FirebaseAuth.instance.currentUser?.uid == uid) {
      setState(() {
        _loading = true;
        _error = null;
      });
    }
    try {
      await _history.prepareHistory();
      if (!mounted || FirebaseAuth.instance.currentUser?.uid != uid) return;
      setState(() {
        _orders = _history.watchOwnOrders();
        _loading = false;
      });
    } on FirebaseFunctionsException catch (error) {
      if (!mounted || FirebaseAuth.instance.currentUser?.uid != uid) return;
      setState(() {
        _loading = false;
        _error = switch (error.code) {
          'unauthenticated' => 'Entre na sua conta para consultar os pedidos.',
          'permission-denied' =>
            'O servidor não autorizou a consulta deste histórico.',
          'failed-precondition' =>
            'A consulta do histórico ainda precisa de um índice do Firestore configurado.',
          'not-found' ||
          'unavailable' =>
            'O serviço de histórico ainda não está implantado ou disponível.',
          _ => 'Não foi possível preparar o histórico (${error.code}).',
        };
      });
    } catch (_) {
      if (!mounted || FirebaseAuth.instance.currentUser?.uid != uid) return;
      setState(() {
        _loading = false;
        _error = 'Não foi possível preparar o histórico. Tente novamente.';
      });
    }
  }

  @override
  void dispose() {
    _authSubscription?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Meus pedidos'),
        actions: [
          IconButton(
            onPressed: _loading || _customerUid == null
                ? null
                : () => _prepareHistory(_customerUid!),
            icon: const Icon(Icons.refresh),
            tooltip: 'Atualizar pedidos',
          ),
        ],
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 900),
            child: _buildBody(context),
          ),
        ),
      ),
    );
  }

  Widget _buildBody(BuildContext context) {
    if (_customerUid == null) {
      return const _HistoryMessage(
        icon: Icons.account_circle_outlined,
        message: 'Entre na sua conta para consultar os pedidos.',
      );
    }
    if (_loading) return const Center(child: CircularProgressIndicator());
    if (_error != null) {
      return _HistoryMessage(
        icon: Icons.cloud_off_outlined,
        message: _error!,
        action: OutlinedButton.icon(
          onPressed: () => _prepareHistory(_customerUid!),
          icon: const Icon(Icons.refresh),
          label: const Text('Tentar novamente'),
        ),
      );
    }

    return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
      stream: _orders,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          final denied = snapshot.error is FirebaseException &&
              (snapshot.error as FirebaseException).code == 'permission-denied';
          return _HistoryMessage(
            icon: Icons.cloud_off_outlined,
            message: denied
                ? 'As regras do Firestore não permitem ler o histórico desta conta. Libere somente a leitura do próprio histórico e negue gravações pelo cliente.'
                : 'Não foi possível atualizar o histórico de pedidos.',
            action: OutlinedButton.icon(
              onPressed: () => _prepareHistory(_customerUid!),
              icon: const Icon(Icons.refresh),
              label: const Text('Tentar novamente'),
            ),
          );
        }
        if (snapshot.connectionState == ConnectionState.waiting &&
            !snapshot.hasData) {
          return const Center(child: CircularProgressIndicator());
        }

        final documents = snapshot.data?.docs ?? const [];
        if (documents.isEmpty) {
          return const _HistoryMessage(
            icon: Icons.receipt_long_outlined,
            message: 'Você ainda não tem pedidos registrados.',
          );
        }

        final orders = documents.map(_parseOrder).toList(growable: false);
        return ListView.separated(
          padding: const EdgeInsets.all(16),
          itemCount: orders.length,
          separatorBuilder: (_, __) => const SizedBox(height: 12),
          itemBuilder: (context, index) =>
              _CustomerOrderCard(order: orders[index]),
        );
      },
    );
  }
}

StoreOrder _parseOrder(QueryDocumentSnapshot<Map<String, dynamic>> document) {
  final data = document.data();
  final createdAt = data['createdAt'];
  final millis = createdAt is Timestamp
      ? createdAt.millisecondsSinceEpoch
      : data['createdAtMillis'];
  return StoreOrder.fromMap({
    ...data,
    'id': data['orderId'] is String ? data['orderId'] : document.id,
    'createdAtMillis': millis,
  });
}

class _CustomerOrderCard extends StatelessWidget {
  const _CustomerOrderCard({required this.order});

  final StoreOrder order;

  @override
  Widget build(BuildContext context) {
    final date = order.createdAt;
    final dateLabel = date == null
        ? 'Data não disponível'
        : '${_twoDigits(date.toLocal().day)}/${_twoDigits(date.toLocal().month)}/${date.toLocal().year} ${_twoDigits(date.toLocal().hour)}:${_twoDigits(date.toLocal().minute)}';
    final storeName = order.storeName?.trim();

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 12,
              runSpacing: 8,
              children: [
                Text(
                  storeName == null || storeName.isEmpty
                      ? 'Nome da loja não registrado'
                      : storeName,
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                Chip(label: Text(order.status.label)),
              ],
            ),
            const SizedBox(height: 4),
            Text('Pedido ${order.id}',
                style: Theme.of(context).textTheme.bodyMedium),
            Text('Código da loja: ${order.storeCode}',
                style: Theme.of(context).textTheme.bodySmall),
            Text(dateLabel, style: Theme.of(context).textTheme.bodySmall),
            const SizedBox(height: 12),
            for (final item in order.items)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 3),
                child: Text(
                  '${item.quantity?.toString() ?? '—'} × ${item.name ?? 'Nome não registrado'}'
                  ' — ${_money(item.unitPrice)} cada — ${_money(item.subtotal)}',
                  style: Theme.of(context).textTheme.bodyMedium,
                ),
              ),
            const Divider(height: 24),
            Text(
              'Total: ${_money(order.total)}',
              style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    color: AppColors.textPrimary,
                    fontWeight: FontWeight.w700,
                  ),
            ),
          ],
        ),
      ),
    );
  }
}

class _HistoryMessage extends StatelessWidget {
  const _HistoryMessage(
      {required this.icon, required this.message, this.action});

  final IconData icon;
  final String message;
  final Widget? action;

  @override
  Widget build(BuildContext context) => Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 48, color: AppColors.textSecondary),
              const SizedBox(height: 12),
              Text(message, textAlign: TextAlign.center),
              if (action != null) ...[
                const SizedBox(height: 16),
                action!,
              ],
            ],
          ),
        ),
      );
}

String _money(num? value) =>
    value == null ? 'Não disponível' : 'R\$ ${value.toStringAsFixed(2)}';

String _twoDigits(int value) => value.toString().padLeft(2, '0');
