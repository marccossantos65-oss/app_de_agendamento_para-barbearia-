import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter/material.dart';

import '../models/store_access.dart';
import '../core/theme/app_colors.dart';
import '../models/store_order.dart';

class SellerOrdersScreen extends StatefulWidget {
  const SellerOrdersScreen({super.key, required this.access});

  final StoreAccess access;

  @override
  State<SellerOrdersScreen> createState() => _SellerOrdersScreenState();
}

class _SellerOrdersScreenState extends State<SellerOrdersScreen> {
  static final _functions = FirebaseFunctions.instanceFor(
    region: 'southamerica-east1',
  );

  List<StoreOrder> _orders = const [];
  bool _loading = true;
  String? _error;
  final Set<String> _updatingOrders = {};

  @override
  void initState() {
    super.initState();
    if (widget.access.allows(StorePermission.viewOrders)) {
      _loadOrders();
    } else {
      _loading = false;
    }
  }

  Future<void> _loadOrders() async {
    if (mounted) {
      setState(() {
        _loading = true;
        _error = null;
      });
    }
    try {
      final result = await _functions
          .httpsCallable('listSellerOrders')
          .call<Map<String, dynamic>>();
      final rawOrders = result.data['orders'];
      if (rawOrders is! List) {
        throw const FormatException('Resposta inválida da função de pedidos.');
      }
      final orders = rawOrders
          .whereType<Map>()
          .map((data) => StoreOrder.fromMap(Map<String, dynamic>.from(data)))
          .where((order) => order.id.isNotEmpty)
          .toList(growable: false);
      if (!mounted) return;
      setState(() {
        _orders = orders;
        _loading = false;
      });
    } on FirebaseFunctionsException catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = switch (error.code) {
          'unauthenticated' =>
            'Entre na conta do lojista para consultar pedidos.',
          'permission-denied' =>
            'Esta conta não tem a permissão de pedidos emitida pelo servidor.',
          'failed-precondition' =>
            'A conta precisa de uma autorização de proprietário emitida pelo servidor.',
          'not-found' ||
          'unavailable' =>
            'O serviço de pedidos ainda não está implantado ou disponível.',
          _ => 'Não foi possível consultar os pedidos (${error.code}).',
        };
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = 'Não foi possível carregar os pedidos. Tente novamente.';
      });
    }
  }

  Future<void> _updateStatus(StoreOrder order, StoreOrderStatus status) async {
    setState(() {
      _updatingOrders.add(order.id);
    });
    try {
      await _functions
          .httpsCallable('updateSellerOrderStatus')
          .call<Map<String, dynamic>>({
        'orderId': order.id,
        'status': status.value,
      });
      await _loadOrders();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Pedido atualizado para ${status.label}.')),
      );
    } on FirebaseFunctionsException catch (error) {
      if (!mounted) return;
      final message = error.code == 'permission-denied' ||
              error.code == 'failed-precondition'
          ? 'A conta não está autorizada a alterar este pedido ou essa transição não é permitida.'
          : 'Não foi possível atualizar o pedido (${error.code}).';
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(message)));
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Não foi possível atualizar o pedido.')),
      );
    } finally {
      if (mounted) {
        setState(() {
          _updatingOrders.remove(order.id);
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.access.allows(StorePermission.viewOrders)) {
      return Scaffold(
        appBar: AppBar(title: const Text('Pedidos')),
        body: const Center(
          child: Text('Você não tem permissão para ver pedidos.'),
        ),
      );
    }
    return Scaffold(
      appBar: AppBar(
        title: const Text('Pedidos'),
        actions: [
          IconButton(
            onPressed: _loading ? null : _loadOrders,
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
    if (_loading) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_error != null) {
      return _MessageState(
        icon: Icons.cloud_off_outlined,
        message: _error!,
        action: OutlinedButton.icon(
          onPressed: _loadOrders,
          icon: const Icon(Icons.refresh),
          label: const Text('Tentar novamente'),
        ),
      );
    }
    if (_orders.isEmpty) {
      return const _MessageState(
        icon: Icons.receipt_long_outlined,
        message: 'Ainda não há pedidos para esta loja.',
      );
    }
    return ListView.separated(
      padding: const EdgeInsets.all(16),
      itemCount: _orders.length,
      separatorBuilder: (_, __) => const SizedBox(height: 12),
      itemBuilder: (context, index) => _OrderCard(
        order: _orders[index],
        updating: _updatingOrders.contains(_orders[index].id),
        canUpdate: widget.access.allows(StorePermission.updateOrderStatus),
        onUpdateStatus: (status) => _updateStatus(_orders[index], status),
      ),
    );
  }
}

class _OrderCard extends StatelessWidget {
  const _OrderCard({
    required this.order,
    required this.updating,
    required this.canUpdate,
    required this.onUpdateStatus,
  });

  final StoreOrder order;
  final bool updating;
  final bool canUpdate;
  final ValueChanged<StoreOrderStatus> onUpdateStatus;

  @override
  Widget build(BuildContext context) {
    final date = order.createdAt;
    final dateText = date == null
        ? 'Data não disponível'
        : '${_twoDigits(date.toLocal().day)}/${_twoDigits(date.toLocal().month)}/${date.toLocal().year} ${_twoDigits(date.toLocal().hour)}:${_twoDigits(date.toLocal().minute)}';

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            LayoutBuilder(
              builder: (context, constraints) {
                final status = Chip(label: Text(order.status.label));
                final action = !canUpdate || order.status.nextStatuses.isEmpty
                    ? const SizedBox.shrink()
                    : PopupMenuButton<StoreOrderStatus>(
                        enabled: !updating,
                        tooltip: 'Atualizar status',
                        onSelected: onUpdateStatus,
                        itemBuilder: (context) => order.status.nextStatuses
                            .map((status) => PopupMenuItem(
                                  value: status,
                                  child: Text(status.label),
                                ))
                            .toList(growable: false),
                        child: Padding(
                          padding: const EdgeInsets.all(8),
                          child: updating
                              ? const SizedBox(
                                  width: 20,
                                  height: 20,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                  ),
                                )
                              : const Icon(Icons.more_vert),
                        ),
                      );
                if (constraints.maxWidth < 520) {
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Pedido ${order.id}',
                          style: Theme.of(context).textTheme.titleMedium),
                      Row(children: [status, const Spacer(), action]),
                    ],
                  );
                }
                return Row(
                  children: [
                    Expanded(
                      child: Text('Pedido ${order.id}',
                          style: Theme.of(context).textTheme.titleMedium),
                    ),
                    status,
                    action,
                  ],
                );
              },
            ),
            const SizedBox(height: 4),
            Text('Loja: ${order.storeCode}',
                style: Theme.of(context).textTheme.bodySmall),
            Text(dateText, style: Theme.of(context).textTheme.bodySmall),
            const SizedBox(height: 12),
            for (final item in order.items)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 3),
                child: Text(
                  '${item.quantity?.toString() ?? '—'} × ${item.name ?? 'Nome não disponível'}'
                  ' a ${_money(item.unitPrice)} — ${_money(item.subtotal)}',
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

class _MessageState extends StatelessWidget {
  const _MessageState({required this.icon, required this.message, this.action});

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
            Icon(icon, size: 44, color: AppColors.textSecondary),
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
}

String _money(num? value) =>
    value == null ? 'Não disponível' : 'R\$ ${value.toStringAsFixed(2)}';

String _twoDigits(int value) => value.toString().padLeft(2, '0');
