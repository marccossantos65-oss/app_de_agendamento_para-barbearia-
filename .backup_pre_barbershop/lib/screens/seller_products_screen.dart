import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../models/store_access.dart';
import '../core/theme/app_colors.dart';
import 'seller_product_form_screen.dart';

class SellerProductsScreen extends StatefulWidget {
  const SellerProductsScreen({super.key, required this.access});

  final StoreAccess access;

  @override
  State<SellerProductsScreen> createState() => _SellerProductsScreenState();
}

class _SellerProductsScreenState extends State<SellerProductsScreen> {
  final _searchController = TextEditingController();
  String? _ownerUid;
  Stream<QuerySnapshot<Map<String, dynamic>>>? _productStream;
  StreamSubscription<User?>? _authSubscription;
  _ProductFilter _filter = _ProductFilter.all;
  _ProductSort _sort = _ProductSort.name;
  int? _lowStockThreshold;

  @override
  void initState() {
    super.initState();
    _ownerUid = FirebaseAuth.instance.currentUser?.uid;
    _productStream = _streamFor(_ownerUid);
    _authSubscription = FirebaseAuth.instance.authStateChanges().listen((user) {
      if (!mounted || user?.uid == _ownerUid) return;
      setState(() {
        _ownerUid = user?.uid;
        _productStream = _streamFor(_ownerUid);
        _filter = _ProductFilter.all;
        _lowStockThreshold = null;
        _searchController.clear();
      });
    });
  }

  Stream<QuerySnapshot<Map<String, dynamic>>>? _streamFor(String? uid) {
    if (uid == null) return null;
    return FirebaseFirestore.instance
        .collection('users')
        .doc(uid)
        .collection('products')
        .snapshots();
  }

  @override
  void dispose() {
    _searchController.dispose();
    _authSubscription?.cancel();
    super.dispose();
  }

  Future<void> _selectFilter(_ProductFilter filter) async {
    if (filter == _ProductFilter.lowStock) {
      final threshold = await _askLowStockThreshold();
      if (threshold == null || !mounted) return;
      setState(() {
        _lowStockThreshold = threshold;
        _filter = filter;
      });
      return;
    }
    setState(() => _filter = filter);
  }

  Future<int?> _askLowStockThreshold() async {
    final controller = TextEditingController(
      text: _lowStockThreshold?.toString() ?? '',
    );
    String? errorMessage;
    final result = await showDialog<int>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: const Text('Definir estoque baixo'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Informe o limite de unidades. Produtos com estoque igual ou abaixo dele, inclusive zerados, serão exibidos.',
              ),
              const SizedBox(height: 12),
              TextField(
                controller: controller,
                autofocus: true,
                keyboardType: TextInputType.number,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                decoration: InputDecoration(
                  labelText: 'Limite de unidades',
                  border: const OutlineInputBorder(),
                  errorText: errorMessage,
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('Cancelar'),
            ),
            ElevatedButton(
              onPressed: () {
                final value = int.tryParse(controller.text.trim());
                if (value == null || value < 0) {
                  setDialogState(() {
                    errorMessage =
                        'Informe um número inteiro igual ou maior que zero.';
                  });
                  return;
                }
                Navigator.of(context).pop(value);
              },
              child: const Text('Aplicar'),
            ),
          ],
        ),
      ),
    );
    controller.dispose();
    return result;
  }

  List<QueryDocumentSnapshot<Map<String, dynamic>>> _visibleProducts(
    List<QueryDocumentSnapshot<Map<String, dynamic>>> documents,
  ) {
    final search = _searchController.text.trim().toLowerCase();
    final filtered = documents.where((document) {
      final data = document.data();
      final name = data['name'];
      if (search.isNotEmpty &&
          (name is! String || !name.toLowerCase().contains(search))) {
        return false;
      }
      switch (_filter) {
        case _ProductFilter.all:
          return true;
        case _ProductFilter.available:
          return data['isAvailable'] == true;
        case _ProductFilter.unavailable:
          return data['isAvailable'] == false;
        case _ProductFilter.lowStock:
          final stock = data['stockQuantity'];
          return stock is num &&
              stock.isFinite &&
              stock.toInt() == stock &&
              stock >= 0 &&
              stock <= (_lowStockThreshold ?? -1);
      }
    }).toList();

    filtered.sort((first, second) {
      final firstData = first.data();
      final secondData = second.data();
      if (_sort == _ProductSort.name) {
        final firstName = firstData['name'];
        final secondName = secondData['name'];
        return (firstName is String ? firstName.toLowerCase() : '')
            .compareTo(secondName is String ? secondName.toLowerCase() : '');
      }
      final firstPrice = firstData['price'];
      final secondPrice = secondData['price'];
      if (firstPrice is! num) return secondPrice is! num ? 0 : 1;
      if (secondPrice is! num) return -1;
      return firstPrice.compareTo(secondPrice);
    });
    return filtered;
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.access.isOwner) {
      return Scaffold(
        appBar: AppBar(title: const Text('Produtos')),
        body: const Center(
          child: Text(
            'A consulta de produtos para funcionários ainda depende de uma integração segura com a loja proprietária.',
            textAlign: TextAlign.center,
          ),
        ),
      );
    }
    if (_ownerUid == null ||
        _productStream == null ||
        FirebaseAuth.instance.currentUser?.uid != _ownerUid) {
      return Scaffold(
        appBar: AppBar(title: const Text('Produtos')),
        body: const _MessageState(
          icon: Icons.account_circle_outlined,
          message: 'Entre em uma conta de vendedor para consultar os produtos.',
        ),
      );
    }

    return Scaffold(
      appBar: AppBar(title: const Text('Produtos')),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 900),
            child: StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
              stream: _productStream,
              builder: (context, snapshot) {
                if (snapshot.hasError) {
                  final denied = snapshot.error is FirebaseException &&
                      (snapshot.error as FirebaseException).code ==
                          'permission-denied';
                  return _MessageState(
                    icon: Icons.cloud_off_outlined,
                    message: denied
                        ? 'O Firestore negou acesso aos produtos desta conta. Verifique as regras de segurança.'
                        : 'Não foi possível consultar os produtos. Tente novamente mais tarde.',
                    action: OutlinedButton.icon(
                      onPressed: () => setState(() {
                        _productStream = _streamFor(_ownerUid);
                      }),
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
                  return _MessageState(
                    icon: Icons.inventory_2_outlined,
                    message: 'Você ainda não cadastrou produtos.',
                    action: widget.access.allows(StorePermission.createProducts)
                        ? _AddProductButton(access: widget.access)
                        : null,
                  );
                }

                final visible = _visibleProducts(documents);
                return Column(
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
                      child: Column(
                        children: [
                          TextField(
                            controller: _searchController,
                            onChanged: (_) => setState(() {}),
                            decoration: InputDecoration(
                              labelText: 'Pesquisar produto',
                              prefixIcon: const Icon(Icons.search),
                              suffixIcon: _searchController.text.isEmpty
                                  ? null
                                  : IconButton(
                                      tooltip: 'Limpar pesquisa',
                                      onPressed: () {
                                        _searchController.clear();
                                        setState(() {});
                                      },
                                      icon: const Icon(Icons.clear),
                                    ),
                              border: const OutlineInputBorder(),
                            ),
                          ),
                          const SizedBox(height: 12),
                          LayoutBuilder(
                            builder: (context, constraints) {
                              final filter =
                                  DropdownButtonFormField<_ProductFilter>(
                                value: _filter,
                                isExpanded: true,
                                decoration: const InputDecoration(
                                  labelText: 'Filtrar',
                                  border: OutlineInputBorder(),
                                ),
                                items: [
                                  const DropdownMenuItem(
                                    value: _ProductFilter.all,
                                    child: Text('Todos'),
                                  ),
                                  const DropdownMenuItem(
                                    value: _ProductFilter.available,
                                    child: Text('Disponíveis'),
                                  ),
                                  const DropdownMenuItem(
                                    value: _ProductFilter.unavailable,
                                    child: Text('Indisponíveis'),
                                  ),
                                  DropdownMenuItem(
                                    value: _ProductFilter.lowStock,
                                    child: Text(_lowStockThreshold == null
                                        ? 'Estoque baixo ou zerado…'
                                        : 'Estoque baixo (≤ $_lowStockThreshold)'),
                                  ),
                                ],
                                onChanged: (value) {
                                  if (value != null) _selectFilter(value);
                                },
                              );
                              final sort =
                                  DropdownButtonFormField<_ProductSort>(
                                value: _sort,
                                isExpanded: true,
                                decoration: const InputDecoration(
                                  labelText: 'Ordenar por',
                                  border: OutlineInputBorder(),
                                ),
                                items: const [
                                  DropdownMenuItem(
                                    value: _ProductSort.name,
                                    child: Text('Nome A–Z'),
                                  ),
                                  DropdownMenuItem(
                                    value: _ProductSort.price,
                                    child: Text('Preço menor–maior'),
                                  ),
                                ],
                                onChanged: (value) {
                                  if (value != null) {
                                    setState(() => _sort = value);
                                  }
                                },
                              );
                              if (constraints.maxWidth < 560) {
                                return Column(
                                  children: [
                                    filter,
                                    const SizedBox(height: 12),
                                    sort,
                                  ],
                                );
                              }
                              return Row(
                                children: [
                                  Expanded(child: filter),
                                  const SizedBox(width: 12),
                                  Expanded(child: sort),
                                ],
                              );
                            },
                          ),
                        ],
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      child: Align(
                        alignment: Alignment.centerLeft,
                        child: Text(
                          '${visible.length} de ${documents.length} produtos',
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ),
                    ),
                    const SizedBox(height: 8),
                    Expanded(
                      child: visible.isEmpty
                          ? const _MessageState(
                              icon: Icons.search_off_outlined,
                              message:
                                  'Nenhum produto corresponde à pesquisa e aos filtros selecionados.',
                            )
                          : ListView.builder(
                              padding: const EdgeInsets.fromLTRB(16, 4, 16, 96),
                              itemCount: visible.length,
                              itemBuilder: (context, index) {
                                final document = visible[index];
                                return _ProductListItem(
                                  uid: _ownerUid!,
                                  productId: document.id,
                                  data: document.data(),
                                  access: widget.access,
                                );
                              },
                            ),
                    ),
                  ],
                );
              },
            ),
          ),
        ),
      ),
      floatingActionButton: widget.access.allows(StorePermission.createProducts)
          ? FloatingActionButton.extended(
              onPressed: () => _openForm(context, widget.access),
              icon: const Icon(Icons.add),
              label: const Text('Cadastrar produto'),
            )
          : null,
    );
  }
}

enum _ProductFilter { all, available, unavailable, lowStock }

enum _ProductSort { name, price }

void _openForm(
  BuildContext context,
  StoreAccess access, {
  String? productId,
}) {
  Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => SellerProductFormScreen(
        access: access,
        productId: productId,
      ),
    ),
  );
}

class _AddProductButton extends StatelessWidget {
  const _AddProductButton({required this.access});

  final StoreAccess access;

  @override
  Widget build(BuildContext context) => OutlinedButton.icon(
        onPressed: () => _openForm(context, access),
        icon: const Icon(Icons.add),
        label: const Text('Cadastrar produto'),
      );
}

class _ProductListItem extends StatelessWidget {
  const _ProductListItem({
    required this.uid,
    required this.productId,
    required this.data,
    required this.access,
  });

  final String uid;
  final String productId;
  final Map<String, dynamic> data;
  final StoreAccess access;

  @override
  Widget build(BuildContext context) {
    final name = data['name'];
    final price = data['price'];
    final stock = data['stockQuantity'];
    final available = data['isAvailable'];
    final images = data['imageUrls'];
    final imageUrl =
        images is List && images.isNotEmpty && images.first is String
            ? (images.first as String).trim()
            : null;
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: ListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 8),
        leading: imageUrl != null && imageUrl.isNotEmpty
            ? ClipRRect(
                borderRadius: BorderRadius.circular(8),
                child: Image.network(
                  imageUrl,
                  width: 52,
                  height: 52,
                  fit: BoxFit.cover,
                  errorBuilder: (_, __, ___) => const CircleAvatar(
                    backgroundColor: AppColors.background,
                    child: Icon(Icons.inventory_2_outlined),
                  ),
                ),
              )
            : const CircleAvatar(
                backgroundColor: AppColors.background,
                child: Icon(Icons.inventory_2_outlined),
              ),
        title: Text(
          name is String && name.trim().isNotEmpty ? name.trim() : 'Sem nome',
          style: Theme.of(context).textTheme.titleMedium,
        ),
        subtitle: Padding(
          padding: const EdgeInsets.only(top: 6),
          child: Wrap(
            spacing: 16,
            runSpacing: 6,
            children: [
              if (price is num)
                Text(_formatPrice(price),
                    style: Theme.of(context).textTheme.bodyMedium),
              if (stock is num)
                _StockLabel(quantity: stock)
              else
                const Text('Estoque não informado'),
              if (available is bool)
                _AvailabilityLabel(available: available)
              else
                const Text('Disponibilidade não informada'),
            ],
          ),
        ),
        trailing: Wrap(
          spacing: 0,
          children: [
            if (access.allows(StorePermission.editProducts) &&
                access.allows(StorePermission.manageStock))
              IconButton(
                tooltip: 'Editar produto',
                icon: const Icon(Icons.edit_outlined),
                onPressed: () => _openForm(
                  context,
                  access,
                  productId: productId,
                ),
              ),
            if (access.allows(StorePermission.deleteProducts))
              IconButton(
                tooltip: 'Excluir produto',
                icon: Icon(Icons.delete_outline,
                    color: Theme.of(context).colorScheme.error),
                onPressed: () => _confirmProductDeletion(
                  context,
                  uid: uid,
                  productId: productId,
                  productName: name is String ? name : 'este produto',
                  access: access,
                ),
              ),
          ],
        ),
      ),
    );
  }
}

Future<void> _confirmProductDeletion(
  BuildContext context, {
  required String uid,
  required String productId,
  required String productName,
  required StoreAccess access,
}) async {
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: const Text('Excluir produto?'),
      content: Text(
        'O produto "$productName" será removido. Esta ação não pode ser desfeita.',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: const Text('Cancelar'),
        ),
        TextButton(
          onPressed: () => Navigator.of(context).pop(true),
          child: Text(
            'Excluir',
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          ),
        ),
      ],
    ),
  );
  if (confirmed != true || !context.mounted) return;

  final user = FirebaseAuth.instance.currentUser;
  if (user == null || user.uid != uid) {
    await _showProductActionError(
      context,
      'A conta ativa mudou. Entre novamente como o lojista dono do produto.',
    );
    return;
  }
  final currentAccess = await StoreAccess.forUser(user, forceRefresh: true);
  if (!context.mounted) return;
  if (!access.allows(StorePermission.deleteProducts) ||
      !currentAccess.allows(StorePermission.deleteProducts)) {
    await _showProductActionError(
      context,
      'Esta conta não tem permissão para excluir produtos.',
    );
    return;
  }

  showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (_) => const AlertDialog(
      content: Row(
        children: [
          CircularProgressIndicator(),
          SizedBox(width: 20),
          Expanded(child: Text('Excluindo produto…')),
        ],
      ),
    ),
  );

  final productReference = FirebaseFirestore.instance
      .collection('users')
      .doc(uid)
      .collection('products')
      .doc(productId);
  try {
    await productReference.delete();
  } on FirebaseException catch (error) {
    if (context.mounted) Navigator.of(context, rootNavigator: true).pop();
    final message = error.code == 'permission-denied'
        ? 'O Firestore negou a exclusão deste produto. Nenhum arquivo do Storage foi removido.'
        : 'Não foi possível excluir o produto no Firestore (${error.code}). Nenhum arquivo do Storage foi removido.';
    if (context.mounted) await _showProductActionError(context, message);
    return;
  } catch (_) {
    if (context.mounted) Navigator.of(context, rootNavigator: true).pop();
    if (context.mounted) {
      await _showProductActionError(
        context,
        'Não foi possível excluir o produto no Firestore. Nenhum arquivo do Storage foi removido.',
      );
    }
    return;
  }

  try {
    final imagesReference = FirebaseStorage.instance
        .ref()
        .child('users/$uid/products/$productId/images');
    await _deleteStorageTree(imagesReference);
    if (!context.mounted) return;
    Navigator.of(context, rootNavigator: true).pop();
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Produto e imagens excluídos.')),
    );
  } on FirebaseException catch (error) {
    if (context.mounted) Navigator.of(context, rootNavigator: true).pop();
    final permission = _isStoragePermissionError(error);
    final message = permission
        ? 'O produto foi removido do Firestore, mas o Storage negou a limpeza das imagens. Alguns arquivos podem permanecer no caminho deste produto.'
        : 'O produto foi removido do Firestore, mas ocorreu uma falha ao limpar as imagens (${error.code}). Alguns arquivos podem permanecer no Storage.';
    if (context.mounted) await _showProductActionError(context, message);
  } catch (_) {
    if (context.mounted) Navigator.of(context, rootNavigator: true).pop();
    if (context.mounted) {
      await _showProductActionError(
        context,
        'O produto foi removido do Firestore, mas não foi possível concluir a limpeza das imagens. Alguns arquivos podem permanecer no Storage.',
      );
    }
  }
}

bool _isStoragePermissionError(FirebaseException error) =>
    error.code == 'permission-denied' || error.code == 'unauthorized';

Future<void> _deleteStorageTree(Reference reference) async {
  final contents = await reference.listAll();
  for (final item in contents.items) {
    await item.delete();
  }
  for (final prefix in contents.prefixes) {
    await _deleteStorageTree(prefix);
  }
}

Future<void> _showProductActionError(
  BuildContext context,
  String message,
) async {
  await showDialog<void>(
    context: context,
    builder: (context) => AlertDialog(
      title: const Text('Não foi possível concluir a ação'),
      content: Text(message),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Entendi'),
        ),
      ],
    ),
  );
}

String _formatPrice(num value) {
  final fixed = value.toStringAsFixed(2);
  final parts = fixed.split('.');
  final whole = parts[0].replaceAllMapped(
    RegExp(r'\B(?=(\d{3})+(?!\d))'),
    (_) => '.',
  );
  return 'R\$ $whole,${parts[1]}';
}

class _AvailabilityLabel extends StatelessWidget {
  const _AvailabilityLabel({required this.available});

  final bool available;

  @override
  Widget build(BuildContext context) => Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
              available
                  ? Icons.check_circle_outline
                  : Icons.do_not_disturb_on_outlined,
              size: 16,
              color: available ? AppColors.primary : AppColors.textSecondary),
          const SizedBox(width: 4),
          Text(available ? 'Disponível' : 'Indisponível'),
        ],
      );
}

class _StockLabel extends StatelessWidget {
  const _StockLabel({required this.quantity});

  final num quantity;

  @override
  Widget build(BuildContext context) {
    final empty = quantity == 0;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (empty) ...[
          Icon(
            Icons.warning_amber_rounded,
            size: 16,
            color: Theme.of(context).colorScheme.error,
          ),
          const SizedBox(width: 4),
        ],
        Text(
          empty ? 'Sem estoque' : 'Estoque: ${quantity.toString()}',
          style: TextStyle(
            color: empty ? Theme.of(context).colorScheme.error : null,
            fontWeight: empty ? FontWeight.w600 : null,
          ),
        ),
      ],
    );
  }
}

class _MessageState extends StatelessWidget {
  const _MessageState({required this.icon, required this.message, this.action});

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
              Icon(icon, size: 44, color: AppColors.textSecondary),
              const SizedBox(height: 12),
              Text(message,
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.bodyLarge),
              if (action != null) ...[
                const SizedBox(height: 16),
                action!,
              ],
            ],
          ),
        ),
      );
}
