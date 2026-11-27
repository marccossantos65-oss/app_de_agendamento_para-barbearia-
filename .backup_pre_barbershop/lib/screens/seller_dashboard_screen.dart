import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

import '../core/app_identity.dart';
import '../models/store_access.dart';
import '../models/store_order.dart';
import '../core/theme/app_colors.dart';
import 'customer_store_entry_screen.dart';
import 'seller_business_profile_screen.dart';
import 'seller_employees_screen.dart';
import 'seller_orders_screen.dart';
import 'seller_products_screen.dart';
import 'seller_store_settings_screen.dart';

/// Painel comercial com resumo ao vivo dos produtos da conta autenticada.
class SellerDashboardScreen extends StatelessWidget {
  const SellerDashboardScreen({
    super.key,
    required this.access,
    this.onLogout,
  });

  final StoreAccess access;
  final Future<void> Function()? onLogout;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Painel da loja'),
        actions: [
          if (onLogout != null)
            IconButton(
              icon: const Icon(Icons.logout),
              onPressed: onLogout,
              tooltip: 'Sair',
            ),
        ],
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const _BusinessHeader(),
              const SizedBox(height: 24),
              Text(
                'Visão geral',
                style: Theme.of(context).textTheme.displayMedium,
              ),
              const SizedBox(height: 12),
              if (access.isOwner) const _ProductSummaryCard(),
              if (access.allows(StorePermission.viewOrders)) ...[
                const SizedBox(height: 12),
                _OrderSummaryCard(access: access),
              ],
              const SizedBox(height: 24),
              Text(
                'Gerenciar loja',
                style: Theme.of(context).textTheme.displayMedium,
              ),
              const SizedBox(height: 12),
              _DashboardActions(access: access),
            ],
          ),
        ),
      ),
    );
  }
}

class _BusinessHeader extends StatelessWidget {
  const _BusinessHeader();

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Container(
          height: 148,
          width: double.infinity,
          decoration: BoxDecoration(
            color: AppColors.surface,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: AppColors.divider),
          ),
          child: const _PlaceholderContent(
            icon: Icons.image_outlined,
            label: 'Imagem de capa',
          ),
        ),
        Transform.translate(
          offset: const Offset(0, -34),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Container(
                  height: 76,
                  width: 76,
                  decoration: BoxDecoration(
                    color: AppColors.background,
                    shape: BoxShape.circle,
                    border: Border.all(color: AppColors.divider, width: 2),
                  ),
                  child: const Icon(
                    Icons.storefront_outlined,
                    color: AppColors.textSecondary,
                    size: 32,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Text(
                      AppIdentity.appName,
                      style: Theme.of(context).textTheme.titleLarge?.copyWith(
                            color: AppColors.textPrimary,
                            fontWeight: FontWeight.w600,
                          ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _ProductSummaryCard extends StatefulWidget {
  const _ProductSummaryCard();

  @override
  State<_ProductSummaryCard> createState() => _ProductSummaryCardState();
}

class _ProductSummaryCardState extends State<_ProductSummaryCard> {
  Stream<QuerySnapshot<Map<String, dynamic>>>? _products;
  String? _ownerUid;
  StreamSubscription<User?>? _authSubscription;

  @override
  void initState() {
    super.initState();
    _setOwner(FirebaseAuth.instance.currentUser?.uid);
    _authSubscription = FirebaseAuth.instance.authStateChanges().listen((user) {
      if (!mounted || user?.uid == _ownerUid) return;
      setState(() => _setOwner(user?.uid));
    });
  }

  void _setOwner(String? uid) {
    _ownerUid = uid;
    _products = uid == null
        ? null
        : FirebaseFirestore.instance
            .collection('users')
            .doc(uid)
            .collection('products')
            .snapshots();
  }

  @override
  void dispose() {
    _authSubscription?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.inventory_2_outlined, size: 28),
                const SizedBox(width: 14),
                Text('Resumo dos produtos',
                    style: Theme.of(context).textTheme.titleMedium),
              ],
            ),
            const SizedBox(height: 12),
            if (_products == null)
              Text(
                'Entre na conta do lojista para consultar o estoque.',
                style: Theme.of(context).textTheme.bodyMedium,
              )
            else
              StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
                stream: _products,
                builder: (context, snapshot) {
                  if (snapshot.hasError) {
                    final denied = snapshot.error is FirebaseException &&
                        (snapshot.error as FirebaseException).code ==
                            'permission-denied';
                    return Text(
                      denied
                          ? 'As regras do Firestore não permitem consultar o resumo.'
                          : 'Não foi possível carregar o resumo dos produtos.',
                      style: Theme.of(context).textTheme.bodyMedium,
                    );
                  }
                  if (snapshot.connectionState == ConnectionState.waiting &&
                      !snapshot.hasData) {
                    return const LinearProgressIndicator();
                  }
                  final documents = snapshot.data?.docs ?? const [];
                  var available = 0;
                  var unavailable = 0;
                  var outOfStock = 0;
                  for (final document in documents) {
                    final data = document.data();
                    if (data['isAvailable'] == true) available++;
                    if (data['isAvailable'] == false) unavailable++;
                    if (data['stockQuantity'] == 0) outOfStock++;
                  }
                  return Wrap(
                    spacing: 18,
                    runSpacing: 8,
                    children: [
                      _SummaryMetric(
                          label: 'Cadastrados', value: documents.length),
                      _SummaryMetric(label: 'Disponíveis', value: available),
                      _SummaryMetric(
                          label: 'Indisponíveis', value: unavailable),
                      _SummaryMetric(label: 'Sem estoque', value: outOfStock),
                    ],
                  );
                },
              ),
          ],
        ),
      ),
    );
  }
}

class _OrderSummaryCard extends StatefulWidget {
  const _OrderSummaryCard({required this.access});

  final StoreAccess access;

  @override
  State<_OrderSummaryCard> createState() => _OrderSummaryCardState();
}

class _OrderSummaryCardState extends State<_OrderSummaryCard> {
  bool _loading = false;
  String? _error;
  List<StoreOrder>? _orders;

  @override
  void initState() {
    super.initState();
    _loadSummary();
  }

  Future<void> _loadSummary() async {
    if (!mounted) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final result = await FirebaseFunctions.instanceFor(
        region: 'southamerica-east1',
      ).httpsCallable('listSellerOrders').call<Map<String, dynamic>>();
      final rawOrders = result.data['orders'];
      if (rawOrders is! List) throw const FormatException();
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
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = 'Não foi possível carregar os pedidos.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Card(
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () => Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (_) => SellerOrdersScreen(access: widget.access),
          ),
        ),
        child: Padding(
          padding: const EdgeInsets.all(18),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Icon(Icons.receipt_long_outlined, size: 28),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Text(
                      'Resumo dos pedidos',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                  ),
                  if (_loading)
                    const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  else
                    IconButton(
                      icon: const Icon(Icons.refresh, size: 20),
                      onPressed: _loadSummary,
                      tooltip: 'Atualizar pedidos',
                      padding: EdgeInsets.zero,
                      constraints: const BoxConstraints(),
                    ),
                ],
              ),
              const SizedBox(height: 12),
              if (_error != null)
                Text(
                  _error!,
                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                        color: Colors.red.shade400,
                      ),
                )
              else if (_orders == null && _loading)
                const LinearProgressIndicator()
              else ...[
                Builder(builder: (context) {
                  final orders = _orders ?? const [];
                  var waitingPayment = 0;
                  var paid = 0;
                  var inTransit = 0;
                  var delivered = 0;
                  for (final order in orders) {
                    switch (order.status) {
                      case StoreOrderStatus.waitingPayment:
                        waitingPayment++;
                        break;
                      case StoreOrderStatus.paid:
                        paid++;
                        break;
                      case StoreOrderStatus.inTransit:
                        inTransit++;
                        break;
                      case StoreOrderStatus.delivered:
                        delivered++;
                        break;
                      default:
                        break;
                    }
                  }
                  return Wrap(
                    spacing: 18,
                    runSpacing: 8,
                    children: [
                      _SummaryMetric(
                        label: 'Total',
                        value: orders.length,
                      ),
                      _SummaryMetric(
                        label: 'Aguardando Pagamento',
                        value: waitingPayment,
                      ),
                      _SummaryMetric(
                        label: 'Pagos',
                        value: paid,
                      ),
                      _SummaryMetric(
                        label: 'Em Trânsito',
                        value: inTransit,
                      ),
                      _SummaryMetric(
                        label: 'Entregues',
                        value: delivered,
                      ),
                    ],
                  );
                }),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _SummaryMetric extends StatelessWidget {
  const _SummaryMetric({required this.label, required this.value});

  final String label;
  final int value;

  @override
  Widget build(BuildContext context) => Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text('$value', style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(width: 5),
          Text(label, style: Theme.of(context).textTheme.bodyMedium),
        ],
      );
}

class _DashboardActions extends StatelessWidget {
  const _DashboardActions({required this.access});

  final StoreAccess access;

  static const _actions = [
    _DashboardAction(
        Icons.inventory_2_outlined, 'Produtos', StorePermission.viewProducts),
    _DashboardAction(Icons.warehouse_outlined, 'Estoque', null,
        ownerOnly: true),
    _DashboardAction(
        Icons.receipt_long_outlined, 'Pedidos', StorePermission.viewOrders),
    _DashboardAction(Icons.storefront_outlined, 'Ver vitrine pública', null),
    _DashboardAction(Icons.store_outlined, 'Perfil comercial',
        StorePermission.editBusinessProfile),
    _DashboardAction(Icons.chat_outlined, 'WhatsApp e contato', null),
    _DashboardAction(Icons.settings_outlined, 'Configurações da loja', null,
        ownerOnly: true),
    _DashboardAction(Icons.groups_outlined, 'Funcionários', null,
        ownerOnly: true),
  ];

  @override
  Widget build(BuildContext context) {
    final visibleActions = _actions.where((action) {
      if (access.role == StoreRole.employee) {
        // Current product/profile clients address users/{auth.uid}; employees
        // must use owner-scoped server/rules adapters before these are exposed.
        return action.label == 'Pedidos' &&
            access.allows(StorePermission.viewOrders);
      }
      if (action.ownerOnly) return access.isOwner;
      if (action.permission != null) {
        return access.allows(action.permission!);
      }
      // Keep legacy owner shortcuts, but do not expose unfinished actions to
      // employees as if those workflows were implemented.
      return access.isOwner;
    }).toList(growable: false);

    return LayoutBuilder(
      builder: (context, constraints) {
        if (visibleActions.isEmpty) {
          return Text(
            'Nenhuma função da loja foi autorizada para esta conta.',
            style: Theme.of(context).textTheme.bodyMedium,
          );
        }
        final columns = constraints.maxWidth >= 600 ? 3 : 2;
        return GridView.builder(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          itemCount: visibleActions.length,
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: columns,
            crossAxisSpacing: 12,
            mainAxisSpacing: 12,
            childAspectRatio: columns == 2 ? 1.4 : 1.2,
          ),
          itemBuilder: (context, index) => _ActionCard(
            action: visibleActions[index],
            access: access,
          ),
        );
      },
    );
  }
}

class _ActionCard extends StatelessWidget {
  const _ActionCard({required this.action, required this.access});

  final _DashboardAction action;
  final StoreAccess access;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: switch (action.label) {
          'Perfil comercial' => () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => SellerBusinessProfileScreen(access: access),
                ),
              ),
          'Produtos' => () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => SellerProductsScreen(access: access),
                ),
              ),
          'Pedidos' => () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => SellerOrdersScreen(access: access),
                ),
              ),
          'Configurações da loja' => () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => SellerStoreSettingsScreen(access: access),
                ),
              ),
          'Funcionários' => () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => SellerEmployeesScreen(access: access),
                ),
              ),
          _ => null,
        },
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Icon(action.icon, size: 26),
              Text(
                action.label,
                style: Theme.of(context).textTheme.titleSmall?.copyWith(
                      color: AppColors.textPrimary,
                      fontWeight: FontWeight.w600,
                    ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _DashboardAction {
  const _DashboardAction(
    this.icon,
    this.label,
    this.permission, {
    this.ownerOnly = false,
  });

  final IconData icon;
  final String label;
  final StorePermission? permission;
  final bool ownerOnly;
}

class _PlaceholderContent extends StatelessWidget {
  const _PlaceholderContent({required this.icon, required this.label});

  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Icon(icon, color: AppColors.textSecondary, size: 30),
        const SizedBox(height: 8),
        Text(label, style: Theme.of(context).textTheme.bodyMedium),
      ],
    );
  }
}
