import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../core/local_dev_mode.dart';
import '../core/theme/app_colors.dart';
import '../models/store_order.dart';
import '../services/storefront_resolver.dart';
import 'login_screen.dart';

/// Vitrine pública da empresa.
///
/// Resolve códigos por uma projeção pública allowlistada no Firestore.
class CustomerStorefrontScreen extends StatefulWidget {
  const CustomerStorefrontScreen({
    super.key,
    this.store,
    this.storeCode,
    this.onWhatsAppContact,
  });

  final CustomerStorefrontData? store;

  /// Code used to look up the public projection. No owner UID is inferred.
  final String? storeCode;

  /// Recebe o número configurado para que a integração de WhatsApp o abra.
  /// A tela não abre links externos sem um callback fornecido pelo app.
  final ValueChanged<String>? onWhatsAppContact;

  @override
  State<CustomerStorefrontScreen> createState() =>
      _CustomerStorefrontScreenState();
}

class _CustomerStorefrontScreenState extends State<CustomerStorefrontScreen> {
  late Future<PublicStoreReference?>? _resolution;

  @override
  void initState() {
    super.initState();
    _resolution = _resolve(widget.storeCode);
  }

  Future<PublicStoreReference?>? _resolve(String? code) {
    if (code == null || code.trim().isEmpty) return null;
    return StorefrontResolver().resolve(code);
  }

  @override
  void didUpdateWidget(covariant CustomerStorefrontScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.storeCode != widget.storeCode) {
      _resolution = _resolve(widget.storeCode);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_resolution != null) {
      return FutureBuilder<PublicStoreReference?>(
        future: _resolution,
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            final denied = snapshot.error is FirebaseException &&
                (snapshot.error as FirebaseException).code ==
                    'permission-denied';
            return _resolutionState(
              context,
              denied
                  ? 'O Firestore negou a leitura da vitrine pública. As regras precisam permitir somente a projeção pública da loja.'
                  : 'Não foi possível consultar este código de loja. Tente novamente.',
              icon: Icons.cloud_off_outlined,
            );
          }
          if (snapshot.connectionState != ConnectionState.done) {
            return Scaffold(
              appBar: AppBar(title: const Text('Loja')),
              body: const Center(child: CircularProgressIndicator()),
            );
          }
          final resolved = snapshot.data;
          if (resolved == null) {
            return _resolutionState(
              context,
              'Código de loja inválido ou não encontrado.',
              icon: Icons.storefront_outlined,
            );
          }
          return _buildStorefront(
            context,
            CustomerStorefrontData(
              companyName: resolved.companyName,
              description: resolved.description,
              whatsappNumber: resolved.whatsapp,
              logoUrl: resolved.logoUrl,
              coverUrl: resolved.coverUrl,
              address: resolved.address,
              city: resolved.city,
              deliveryInformation: resolved.deliveryInformation,
            ),
            storeCode: resolved.code,
          );
        },
      );
    }
    return _buildStorefront(context, widget.store, storeCode: null);
  }

  Widget _resolutionState(BuildContext context, String message,
      {required IconData icon}) {
    return Scaffold(
      appBar: AppBar(title: const Text('Loja')),
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: _ProductMessage(icon: icon, message: message),
        ),
      ),
    );
  }

  Widget _buildStorefront(
      BuildContext context, CustomerStorefrontData? business,
      {required String? storeCode}) {
    final whatsapp = business?.whatsappNumber?.trim();
    final canContact = whatsapp != null &&
        whatsapp.isNotEmpty &&
        widget.onWhatsAppContact != null;

    return Scaffold(
      appBar: AppBar(title: const Text('Loja')),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 1080),
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _StoreHeader(data: business),
                  const SizedBox(height: 24),
                  _BusinessInformation(data: business),
                  const SizedBox(height: 16),
                  if (canContact)
                    ElevatedButton.icon(
                      onPressed: () => widget.onWhatsAppContact!(whatsapp),
                      icon: const Icon(Icons.chat_outlined),
                      label: const Text('Falar pelo WhatsApp'),
                    ),
                  const SizedBox(height: 32),
                  Text(
                    'Produtos',
                    style: Theme.of(context).textTheme.displayMedium,
                  ),
                  const SizedBox(height: 16),
                  _ProductSection(
                    storeCode: storeCode,
                    fallbackProducts: business?.products ?? const [],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Dados comerciais que uma fonte segura pode fornecer à vitrine.
class CustomerStorefrontData {
  const CustomerStorefrontData({
    this.companyName,
    this.logoUrl,
    this.coverUrl,
    this.description,
    this.whatsappNumber,
    this.address,
    this.city,
    this.deliveryInformation,
    this.products = const [],
  });

  final String? companyName;
  final String? logoUrl;
  final String? coverUrl;
  final String? description;
  final String? whatsappNumber;
  final String? address;
  final String? city;
  final String? deliveryInformation;
  final List<CustomerStorefrontProduct> products;
}

/// Informações de apresentação de um produto já existente.
class CustomerStorefrontProduct {
  const CustomerStorefrontProduct({
    required this.name,
    this.productId,
    this.description,
    this.imageUrl,
    this.priceLabel,
    this.priceValue,
    this.availabilityLabel,
    this.isAvailable,
    this.stockQuantity,
    this.deliveryInformation,
  });

  final String name;
  final String? productId;
  final String? description;
  final String? imageUrl;
  final String? priceLabel;
  final num? priceValue;
  final String? availabilityLabel;
  final bool? isAvailable;
  final num? stockQuantity;
  final String? deliveryInformation;
}

class _StoreHeader extends StatelessWidget {
  const _StoreHeader({required this.data});

  final CustomerStorefrontData? data;

  @override
  Widget build(BuildContext context) {
    final companyName = data?.companyName?.trim();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _StoreImage(
          imageUrl: data?.coverUrl,
          icon: Icons.image_outlined,
          label: 'Imagem de capa ainda não disponível',
          height: 210,
          borderRadius: BorderRadius.circular(12),
        ),
        const SizedBox(height: 16),
        LayoutBuilder(
          builder: (context, constraints) {
            final isWide = constraints.maxWidth >= 560;
            final logo = _Logo(data: data);
            final name = Text(
              companyName == null || companyName.isEmpty
                  ? 'Nome da empresa ainda não disponível'
                  : companyName,
              style: Theme.of(context).textTheme.displayMedium,
            );

            if (isWide) {
              return Row(
                children: [
                  logo,
                  const SizedBox(width: 16),
                  Expanded(child: name),
                ],
              );
            }

            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                logo,
                const SizedBox(height: 12),
                name,
              ],
            );
          },
        ),
      ],
    );
  }
}

class _Logo extends StatelessWidget {
  const _Logo({required this.data});

  final CustomerStorefrontData? data;

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(16),
      child: _StoreImage(
        imageUrl: data?.logoUrl,
        icon: Icons.storefront_outlined,
        label: 'Logotipo ainda não disponível',
        height: 88,
        width: 88,
        borderRadius: BorderRadius.zero,
      ),
    );
  }
}

class _BusinessInformation extends StatelessWidget {
  const _BusinessInformation({required this.data});

  final CustomerStorefrontData? data;

  @override
  Widget build(BuildContext context) {
    final description = data?.description?.trim();
    final whatsapp = data?.whatsappNumber?.trim();
    final address = data?.address?.trim();
    final city = data?.city?.trim();
    final delivery = data?.deliveryInformation?.trim();

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Sobre a empresa',
                style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 8),
            Text(
              description == null || description.isEmpty
                  ? 'Descrição comercial ainda não disponível.'
                  : description,
              style: Theme.of(context).textTheme.bodyMedium,
            ),
            if ((address != null && address.isNotEmpty) ||
                (city != null && city.isNotEmpty)) ...[
              const SizedBox(height: 12),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Icon(Icons.location_on_outlined, size: 20),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      [
                        if (address != null && address.isNotEmpty) address,
                        if (city != null && city.isNotEmpty) city,
                      ].join(' — '),
                      style: Theme.of(context).textTheme.bodyMedium,
                    ),
                  ),
                ],
              ),
            ],
            if (delivery != null && delivery.isNotEmpty) ...[
              const SizedBox(height: 12),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Icon(Icons.local_shipping_outlined, size: 20),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      delivery,
                      style: Theme.of(context).textTheme.bodyMedium,
                    ),
                  ),
                ],
              ),
            ],
            const SizedBox(height: 16),
            const Divider(),
            const SizedBox(height: 12),
            Row(
              children: [
                const Icon(Icons.chat_outlined, size: 20),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    whatsapp == null || whatsapp.isEmpty
                        ? 'Contato comercial ainda não disponível'
                        : whatsapp,
                    style: Theme.of(context).textTheme.bodyMedium,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _ProductSection extends StatelessWidget {
  const _ProductSection({
    required this.storeCode,
    required this.fallbackProducts,
  });

  final String? storeCode;
  final List<CustomerStorefrontProduct> fallbackProducts;

  @override
  Widget build(BuildContext context) {
    final code = storeCode?.trim();
    if (code != null && code.isNotEmpty) {
      return _StoreProducts(storeCode: code);
    }

    if (fallbackProducts.isNotEmpty) {
      return _ProductGrid(products: fallbackProducts);
    }
    return const _ProductMessage(
      icon: Icons.storefront_outlined,
      message: 'Informe um código de loja para carregar os produtos.',
    );
  }
}

class _StoreProducts extends StatefulWidget {
  const _StoreProducts({required this.storeCode});

  final String storeCode;

  @override
  State<_StoreProducts> createState() => _StoreProductsState();
}

class _StoreProductsState extends State<_StoreProducts> {
  final GlobalKey _cartKey = GlobalKey();
  final TextEditingController _searchController = TextEditingController();
  final Map<String, int> _quantities = {};
  final Map<String, CustomerStorefrontProduct> _cartProducts = {};
  String _searchText = '';
  bool _availableOnly = false;
  bool _inStockOnly = false;
  bool _isPreparing = false;
  String? _orderError;

  late Stream<QuerySnapshot<Map<String, dynamic>>> _productStream;

  @override
  void initState() {
    super.initState();
    _productStream = _createProductStream(widget.storeCode);
  }

  @override
  void didUpdateWidget(covariant _StoreProducts oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.storeCode != widget.storeCode) {
      _productStream = _createProductStream(widget.storeCode);
      _quantities.clear();
      _cartProducts.clear();
      _searchText = '';
      _searchController.clear();
      _availableOnly = false;
      _inStockOnly = false;
    }
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Stream<QuerySnapshot<Map<String, dynamic>>> _createProductStream(
          String code) =>
      FirebaseFirestore.instance
          .collection('publicStores')
          .doc(code)
          .collection('products')
          .snapshots();

  void _changeQuantity(CustomerStorefrontProduct product, int delta) {
    final id = product.productId;
    if (id == null || id.isEmpty || (delta != 1 && delta != -1)) return;
    final next = (_quantities[id] ?? 0) + delta;
    if (next < 0) return;
    if (delta > 0 &&
        (product.isAvailable != true ||
            product.stockQuantity == null ||
            !product.stockQuantity!.isFinite ||
            product.stockQuantity!.toInt() != product.stockQuantity ||
            product.priceValue == null ||
            !product.priceValue!.isFinite ||
            product.priceValue! <= 0 ||
            next > product.stockQuantity!)) {
      setState(() {
        _orderError = 'A quantidade solicitada excede o estoque disponível.';
      });
      return;
    }
    setState(() {
      if (next == 0) {
        _quantities.remove(id);
        _cartProducts.remove(id);
      } else {
        _quantities[id] = next;
        _cartProducts[id] = product;
      }
      _orderError = null;
    });
  }

  Future<void> _prepareOrder(List<CustomerStorefrontProduct> products) async {
    if (_quantities.isEmpty || _isPreparing) return;
    final code = widget.storeCode;
    if (code.isEmpty) {
      setState(() {
        _orderError = 'Não foi possível identificar a loja deste pedido.';
      });
      return;
    }

    String? acceptedOrderId;
    setState(() {
      _isPreparing = true;
      _orderError = null;
    });
    try {
      if (FirebaseAuth.instance.currentUser == null) {
        await Navigator.of(context).push<void>(
          MaterialPageRoute<void>(
            builder: (_) => LoginScreen(
              onAuthenticated: () => Navigator.of(context).pop(),
            ),
          ),
        );
        if (!mounted || FirebaseAuth.instance.currentUser == null) return;
      }

      final customer = FirebaseAuth.instance.currentUser;
      if (customer == null) return;
      final selected = products
          .where((product) =>
              product.productId != null &&
              _quantities.containsKey(product.productId))
          .toList(growable: false);
      if (selected.length != _quantities.length) {
        throw StateError(
          'Um produto do carrinho não está mais disponível na vitrine. Atualize a lista e tente novamente.',
        );
      }

      final freshSnapshots = await Future.wait(selected.map((product) {
        return FirebaseFirestore.instance
            .collection('publicStores')
            .doc(code)
            .collection('products')
            .doc(product.productId)
            .get(const GetOptions(source: Source.server));
      }));
      if (!mounted) return;
      final lines = <_OrderLine>[];
      for (var index = 0; index < selected.length; index++) {
        final data = freshSnapshots[index].data();
        final product = selected[index];
        final quantity = _quantities[product.productId]!;
        if (data == null || data['isAvailable'] != true) {
          throw StateError('"${product.name}" está indisponível no momento.');
        }
        final currentStock = data['stockQuantity'];
        final currentPrice = data['price'];
        if (currentStock is! num ||
            !currentStock.isFinite ||
            currentStock.toInt() != currentStock ||
            currentStock < quantity) {
          throw StateError(
            'O estoque de "${product.name}" mudou. Revise a quantidade desejada.',
          );
        }
        if (currentPrice is! num ||
            !currentPrice.isFinite ||
            currentPrice <= 0) {
          throw StateError(
            'O preço atual de "${product.name}" não está disponível.',
          );
        }
        lines.add(
          _OrderLine(
            name:
                data['name'] is String ? data['name'] as String : product.name,
            quantity: quantity,
            unitPrice: currentPrice,
            imageUrl: product.imageUrl,
          ),
        );
      }

      final profile = await FirebaseFirestore.instance
          .collection('publicStores')
          .doc(code)
          .get(const GetOptions(source: Source.server));
      if (!mounted) return;
      final profileData = profile.data();
      final storeName = profileData?['companyName'];
      final phone = profileData?['whatsapp'];
      if (storeName is! String || storeName.trim().isEmpty) {
        throw StateError(
          'O lojista precisa configurar o nome da empresa no perfil comercial.',
        );
      }
      if (phone is! String || !_isValidWhatsAppNumber(phone)) {
        throw StateError(
          'O lojista precisa configurar um WhatsApp válido em formato internacional no perfil comercial.',
        );
      }

      final total = lines.fold<double>(
        0,
        (runningTotal, line) =>
            runningTotal + line.unitPrice.toDouble() * line.quantity,
      );
      final accepted = await _showOrderReview(
        storeName.trim(),
        lines,
        total,
      );
      if (!accepted || !mounted) return;

      final imageByProductId = <String, String?>{
        for (final entry in _cartProducts.entries)
          entry.key: entry.value.imageUrl,
      };
      final orderResult = await _createOrderViaFunctionOrDev(
        code: code,
        items: selected
            .map((product) => {
                  'productId': product.productId,
                  'quantity': _quantities[product.productId],
                })
            .toList(growable: false),
      );
      if (!mounted) return;
      setState(() {
        _quantities.clear();
        _cartProducts.clear();
      });
      final response = orderResult;
      final order = StoreOrder.fromMap(response);
      final orderId = order.id;
      final confirmedStoreName = response['storeName'];
      final confirmedPhone = response['whatsapp'];
      if (orderId.isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'O serviço aceitou a solicitação, mas não retornou o identificador. Consulte a loja antes de tentar novamente.',
            ),
          ),
        );
        return;
      }
      acceptedOrderId = orderId;
      final responseLines = order.items
          .map((item) => _OrderLine(
                name: item.name ?? '',
                quantity: item.quantity ?? 0,
                unitPrice: item.unitPrice ?? 0,
                imageUrl: imageByProductId[item.productId],
              ))
          .toList(growable: false);
      final responseComplete = confirmedStoreName is String &&
          confirmedStoreName.trim().isNotEmpty &&
          order.storeCode == code &&
          order.total != null &&
          responseLines.length == selected.length &&
          order.items.every((item) =>
              item.name != null &&
              item.quantity != null &&
              item.quantity! > 0 &&
              item.unitPrice != null);
      final acceptedStoreName =
          responseComplete ? confirmedStoreName : storeName.trim();
      final acceptedLines = responseComplete ? responseLines : <_OrderLine>[];
      final acceptedTotal = responseComplete ? order.total! : 0;
      final hasWhatsApp = confirmedPhone is String &&
          _isValidWhatsAppNumber(confirmedPhone) &&
          acceptedLines.isNotEmpty &&
          responseComplete;
      final shouldOpenWhatsApp = await _showOrderAccepted(
        orderId: orderId,
        total: order.total,
        canOpenWhatsApp: hasWhatsApp,
      );
      if (!mounted) return;
      if (shouldOpenWhatsApp && hasWhatsApp) {
        final message = _buildOrderMessage(
          acceptedStoreName,
          acceptedLines,
          acceptedTotal,
          orderId: orderId,
        );
        final whatsapp = confirmedPhone.replaceAll(RegExp(r'\D'), '');
        final uri = Uri.https('wa.me', '/$whatsapp', {'text': message});
        final launched = await launchUrl(
          uri,
          mode: LaunchMode.externalApplication,
        );
        if (!launched && mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text(
                'A solicitação foi registrada, mas o WhatsApp não abriu. A loja ainda não recebeu uma mensagem por esse canal.',
              ),
            ),
          );
        }
      } else if (!hasWhatsApp && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              responseComplete
                  ? 'Solicitação $orderId registrada. O WhatsApp da loja não está disponível para preparar a mensagem.'
                  : 'Solicitação $orderId registrada. O serviço não retornou o resumo necessário para preparar a mensagem.',
            ),
          ),
        );
      }
    } on FirebaseFunctionsException catch (error) {
      if (!mounted) return;
      if (acceptedOrderId != null) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Solicitação $acceptedOrderId registrada, mas não foi possível abrir o WhatsApp.',
            ),
          ),
        );
        return;
      }
      setState(() {
        _orderError = switch (error.code) {
          'unauthenticated' => 'Entre na sua conta para registrar o pedido.',
          'permission-denied' =>
            'Esta conta não pode solicitar pedidos nesta loja.',
          'failed-precondition' => error.message ??
              'Os dados atuais do produto ou da loja não permitem registrar o pedido. Atualize a vitrine e tente novamente.',
          'not-found' => error.message?.contains('Function') == true
              ? 'A função de pedidos ainda não está implantada ou disponível neste projeto Firebase.'
              : 'O código da loja ou um produto não foi encontrado.',
          'unavailable' ||
          'deadline-exceeded' =>
            'A conexão com o serviço foi interrompida e não foi possível confirmar se a solicitação foi registrada. Verifique com a loja antes de tentar novamente.',
          _ => 'Não foi possível registrar o pedido (${error.code}).',
        };
      });
    } on FirebaseException catch (error) {
      if (!mounted) return;
      if (acceptedOrderId != null) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Solicitação $acceptedOrderId registrada, mas não foi possível abrir o WhatsApp.',
            ),
          ),
        );
        return;
      }
      setState(() {
        _orderError = error.code == 'permission-denied'
            ? 'O Firestore negou a leitura da vitrine pública. As regras precisam autorizar a leitura da projeção pública da loja.'
            : 'Não foi possível validar os dados atuais do pedido (${error.code}).';
      });
    } catch (error) {
      if (!mounted) return;
      if (acceptedOrderId != null) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Solicitação $acceptedOrderId registrada, mas não foi possível abrir o WhatsApp.',
            ),
          ),
        );
        return;
      }
      setState(() {
        _orderError = error is StateError
            ? error.message
            : 'Não foi possível preparar o pedido. Tente novamente.';
      });
    } finally {
      if (mounted) setState(() => _isPreparing = false);
    }
  }

  /// Cria um pedido via Cloud Function, com fallback para modo de
  /// desenvolvimento local quando as Functions não estão implantadas.
  ///
  /// Em modo de desenvolvimento, simula a resposta da Cloud Function
  /// `createStoreOrder` sem depender do plano Blaze nem da implantação remota.
  Future<Map<String, dynamic>> _createOrderViaFunctionOrDev({
    required String code,
    required List<Map<String, dynamic>> items,
  }) async {
    try {
      final result = await FirebaseFunctions.instanceFor(
        region: 'southamerica-east1',
      ).httpsCallable('createStoreOrder').call<Map<String, dynamic>>({
        'storeCode': code,
        'items': items,
      });
      return result.data;
    } on FirebaseFunctionsException catch (e) {
      if (LocalDevConfig.enabled &&
          (e.code == 'unavailable' || e.code == 'not-found')) {
        return _simulateOrderResult(code: code, items: items);
      }
      rethrow;
    }
  }

  /// Simula o resultado de criação de pedido em modo de desenvolvimento local.
  Map<String, dynamic> _simulateOrderResult({
    required String code,
    required List<Map<String, dynamic>> items,
  }) {
    final orderId = 'dev_order_${DateTime.now().millisecondsSinceEpoch}';
    final orderItems = <Map<String, dynamic>>[];
    num total = 0;

    for (final item in items) {
      final productId = item['productId'] as String?;
      final quantity = (item['quantity'] as int?) ?? 1;
      // Usa preço fictício para simulação; em produção vem da Cloud Function.
      final unitPrice = 29.90;
      final subtotal = unitPrice * quantity;
      total += subtotal;
      orderItems.add({
        'productId': productId,
        'name': 'Produto $productId',
        'quantity': quantity,
        'unitPrice': unitPrice,
        'subtotal': subtotal,
      });
    }

    return {
      'id': orderId,
      'storeCode': code,
      'storeName': LocalDevConfig.devCompanyName,
      'whatsapp': LocalDevConfig.devWhatsapp,
      'total': total,
      'items': orderItems,
      'status': 'waitingPayment',
      'createdAt': DateTime.now().millisecondsSinceEpoch,
      'statusUpdatedAt': DateTime.now().millisecondsSinceEpoch,
    };
  }

  Future<bool> _showOrderReview(
    String storeName,
    List<_OrderLine> lines,
    double total,
  ) async {
    return await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
            title: const Text('Confirmar solicitação'),
            content: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text('Loja: $storeName'),
                  const SizedBox(height: 8),
                  const Text(
                    'Resumo prévio: os valores e o estoque serão validados pelo serviço antes do registro.',
                  ),
                  const SizedBox(height: 12),
                  for (final line in lines) ...[
                    Text(line.name),
                    Text(
                      '${line.quantity} × ${_formatStorefrontPrice(line.unitPrice)} = ${_formatStorefrontPrice(line.subtotal)}',
                    ),
                    const SizedBox(height: 8),
                  ],
                  const Divider(),
                  Text('Total: ${_formatStorefrontPrice(total)}'),
                  const SizedBox(height: 12),
                  const Text(
                    'Ao confirmar, a solicitação será registrada sem pagamento. Depois você poderá abrir o WhatsApp para enviar o resumo; o lojista ainda precisará confirmar o pedido.',
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(context).pop(false),
                child: const Text('Voltar'),
              ),
              ElevatedButton.icon(
                onPressed: () => Navigator.of(context).pop(true),
                icon: const Icon(Icons.shopping_bag_outlined),
                label: const Text('Registrar solicitação'),
              ),
            ],
          ),
        ) ??
        false;
  }

  Future<bool> _showOrderAccepted({
    required String orderId,
    required num? total,
    required bool canOpenWhatsApp,
  }) async {
    return await showDialog<bool>(
          context: context,
          barrierDismissible: false,
          builder: (context) => AlertDialog(
            title: const Text('Solicitação registrada'),
            content: Text(
              'Identificador: $orderId\n\n'
              '${total == null ? '' : 'Total registrado: ${_formatStorefrontPrice(total)}\n\n'}'
              'Aguardando confirmação do lojista. Nenhum pagamento foi realizado.',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(context).pop(false),
                child: const Text('Fechar'),
              ),
              if (canOpenWhatsApp)
                ElevatedButton.icon(
                  onPressed: () => Navigator.of(context).pop(true),
                  icon: const Icon(Icons.chat_outlined),
                  label: const Text('Abrir WhatsApp'),
                ),
            ],
          ),
        ) ??
        false;
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
      stream: _productStream,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          final denied = snapshot.error is FirebaseException &&
              (snapshot.error as FirebaseException).code == 'permission-denied';
          final message = denied
              ? 'O Firestore não autorizou a leitura dos produtos desta loja.'
              : 'Não foi possível carregar os produtos desta loja. Verifique a conexão e tente novamente.';
          final retry = OutlinedButton.icon(
            onPressed: () => setState(() {
              _productStream = _createProductStream(widget.storeCode);
            }),
            icon: const Icon(Icons.refresh),
            label: const Text('Tentar novamente'),
          );
          if (_quantities.isEmpty) {
            return _ProductMessage(
              icon: Icons.cloud_off_outlined,
              message: message,
              action: retry,
            );
          }
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _ProductMessage(
                icon: Icons.cloud_off_outlined,
                message: message,
                action: retry,
              ),
              const SizedBox(height: 12),
              _OrderSummary(
                key: _cartKey,
                products: _cartProducts.values.toList(growable: false),
                quantities: _quantities,
                total: null,
                currentProductIds: const {},
                onRemove: (id) => setState(() {
                  _quantities.remove(id);
                  _cartProducts.remove(id);
                }),
              ),
            ],
          );
        }
        if (snapshot.connectionState == ConnectionState.waiting &&
            !snapshot.hasData) {
          return const Padding(
            padding: EdgeInsets.all(32),
            child: Center(child: CircularProgressIndicator()),
          );
        }
        final products = snapshot.data?.docs
                .map((doc) => _productFromFirestore(doc.data(), id: doc.id))
                .toList(growable: false) ??
            const <CustomerStorefrontProduct>[];
        if (products.isEmpty && _quantities.isEmpty) {
          return const _ProductMessage(
            icon: Icons.inventory_2_outlined,
            message: 'Esta loja ainda não possui produtos cadastrados.',
          );
        }
        final cartProducts = <String, CustomerStorefrontProduct>{
          ..._cartProducts,
          for (final product in products)
            if (product.productId != null &&
                _quantities.containsKey(product.productId))
              product.productId!: product,
        };
        final currentProductIds = products
            .map((product) => product.productId)
            .whereType<String>()
            .toSet();
        final normalizedSearch = _searchText.trim().toLowerCase();
        final visibleProducts = products.where((product) {
          if (_availableOnly && product.isAvailable != true) return false;
          if (_inStockOnly && !_hasStock(product)) return false;
          if (normalizedSearch.isNotEmpty &&
              !product.name.toLowerCase().contains(normalizedSearch)) {
            return false;
          }
          return true;
        }).toList(growable: false);
        final selectedCartProducts = cartProducts.values
            .where((product) =>
                product.productId != null &&
                _quantities.containsKey(product.productId))
            .toList(growable: false);
        final cartIsCurrentAndPriced = selectedCartProducts.every((product) {
          final id = product.productId!;
          final quantity = _quantities[id]!;
          final price = product.priceValue;
          final stock = product.stockQuantity;
          return currentProductIds.contains(id) &&
              product.isAvailable == true &&
              price != null &&
              price.isFinite &&
              price > 0 &&
              stock != null &&
              stock.isFinite &&
              stock.toInt() == stock &&
              quantity <= stock;
        });
        final total = cartIsCurrentAndPriced
            ? selectedCartProducts.fold<num>(
                0,
                (runningTotal, product) =>
                    runningTotal +
                    product.priceValue! * _quantities[product.productId!]!,
              )
            : null;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (products.isEmpty)
              const _ProductMessage(
                icon: Icons.inventory_2_outlined,
                message:
                    'Esta loja não possui produtos disponíveis na vitrine atual.',
              )
            else
              Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (_quantities.isNotEmpty) ...[
                    Align(
                      alignment: Alignment.centerRight,
                      child: TextButton.icon(
                        onPressed: () {
                          final cartContext = _cartKey.currentContext;
                          if (cartContext == null) return;
                          Scrollable.ensureVisible(
                            cartContext,
                            duration: const Duration(milliseconds: 250),
                            curve: Curves.easeInOut,
                          );
                        },
                        icon: const Icon(Icons.shopping_cart_outlined),
                        label: Text(
                          'Ir para o carrinho (${_quantities.values.fold<int>(0, (total, quantity) => total + quantity)})',
                        ),
                      ),
                    ),
                  ],
                  TextField(
                    controller: _searchController,
                    onChanged: (value) => setState(() => _searchText = value),
                    textInputAction: TextInputAction.search,
                    decoration: InputDecoration(
                      labelText: 'Pesquisar produtos',
                      hintText: 'Digite o nome do produto',
                      prefixIcon: const Icon(Icons.search),
                      suffixIcon: _searchText.isEmpty
                          ? null
                          : IconButton(
                              onPressed: () {
                                _searchController.clear();
                                setState(() => _searchText = '');
                              },
                              tooltip: 'Limpar pesquisa',
                              icon: const Icon(Icons.close),
                            ),
                      border: const OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 4,
                    children: [
                      FilterChip(
                        label: const Text('Disponíveis'),
                        selected: _availableOnly,
                        onSelected: (selected) => setState(() {
                          _availableOnly = selected;
                        }),
                      ),
                      FilterChip(
                        label: const Text('Com estoque'),
                        selected: _inStockOnly,
                        onSelected: (selected) => setState(() {
                          _inStockOnly = selected;
                        }),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  if (visibleProducts.isEmpty)
                    const _ProductMessage(
                      icon: Icons.search_off_outlined,
                      message:
                          'Nenhum produto corresponde à pesquisa e aos filtros.',
                    )
                  else
                    _ProductGrid(
                      products: visibleProducts,
                      quantities: _quantities,
                      onChangeQuantity: _changeQuantity,
                    ),
                ],
              ),
            if (_quantities.isNotEmpty) ...[
              const SizedBox(height: 16),
              _OrderSummary(
                key: _cartKey,
                products: cartProducts.values.toList(growable: false),
                quantities: _quantities,
                total: total,
                currentProductIds: currentProductIds,
                onRemove: (id) => setState(() {
                  _quantities.remove(id);
                  _cartProducts.remove(id);
                  _orderError = null;
                }),
              ),
              const SizedBox(height: 12),
              if (_orderError != null) ...[
                _OrderError(message: _orderError!),
                const SizedBox(height: 12),
              ],
              ElevatedButton.icon(
                onPressed: _isPreparing ? null : () => _prepareOrder(products),
                icon: _isPreparing
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.shopping_bag_outlined),
                label: Text(_isPreparing
                    ? 'Enviando solicitação…'
                    : 'Revisar e solicitar'),
              ),
            ],
          ],
        );
      },
    );
  }
}

CustomerStorefrontProduct _productFromFirestore(
  Map<String, dynamic> data, {
  String? id,
}) {
  final available = data['isAvailable'];
  final price = data['price'];
  final imageUrls = data['imageUrls'];
  return CustomerStorefrontProduct(
    productId: id,
    name: data['name'] is String ? data['name'] as String : '',
    imageUrl: _primaryImageUrl(imageUrls),
    description:
        data['description'] is String ? data['description'] as String : null,
    priceLabel: price is num && price.isFinite && price > 0
        ? _formatStorefrontPrice(price)
        : null,
    priceValue: price is num ? price : null,
    availabilityLabel: available is bool
        ? available
            ? 'Disponível'
            : 'Indisponível'
        : null,
    isAvailable: available is bool ? available : null,
    stockQuantity:
        data['stockQuantity'] is num ? data['stockQuantity'] as num : null,
    deliveryInformation: data['deliveryInformation'] is String
        ? data['deliveryInformation'] as String
        : null,
  );
}

String? _primaryImageUrl(Object? value) {
  if (value is! List) return null;
  for (final image in value) {
    if (image is String && image.trim().isNotEmpty) return image.trim();
  }
  return null;
}

class _OrderLine {
  const _OrderLine({
    required this.name,
    required this.quantity,
    required this.unitPrice,
    this.imageUrl,
  });

  final String name;
  final int quantity;
  final num unitPrice;
  final String? imageUrl;

  num get subtotal => unitPrice * quantity;
}

bool _isValidWhatsAppNumber(String value) {
  if (!RegExp(r'^\+?[0-9\s().-]+$').hasMatch(value.trim())) return false;
  final digits = value.replaceAll(RegExp(r'\D'), '');
  return RegExp(r'^[1-9][0-9]{7,14}$').hasMatch(digits);
}

bool _hasStock(CustomerStorefrontProduct product) {
  final stock = product.stockQuantity;
  return stock != null && stock.isFinite && stock.toInt() == stock && stock > 0;
}

bool _hasValidProductPrice(CustomerStorefrontProduct product) {
  final price = product.priceValue;
  return price != null && price.isFinite && price > 0;
}

bool _canAddProductToCart(CustomerStorefrontProduct product) =>
    product.isAvailable == true &&
    _hasStock(product) &&
    _hasValidProductPrice(product);

String _buildOrderMessage(
  String storeName,
  List<_OrderLine> lines,
  num total, {
  required String orderId,
}) {
  final buffer = StringBuffer()
    ..writeln(
        'Olá! Gostaria de confirmar a solicitação $orderId na $storeName:')
    ..writeln();
  for (final line in lines) {
    buffer
      ..writeln('• ${line.name}')
      ..writeln(
        '  ${line.quantity} × ${_formatStorefrontPrice(line.unitPrice)} = ${_formatStorefrontPrice(line.subtotal)}',
      );
  }
  buffer
    ..writeln()
    ..writeln('Total: ${_formatStorefrontPrice(total)}');
  return buffer.toString();
}

String _formatStorefrontPrice(num value) {
  final parts = value.toStringAsFixed(2).split('.');
  final whole = parts[0].replaceAllMapped(
    RegExp(r'\B(?=(\d{3})+(?!\d))'),
    (_) => '.',
  );
  return 'R\$ $whole,${parts[1]}';
}

class _ProductMessage extends StatelessWidget {
  const _ProductMessage(
      {required this.icon, required this.message, this.action});

  final IconData icon;
  final String message;
  final Widget? action;

  @override
  Widget build(BuildContext context) => Card(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 32),
          child: Column(
            children: [
              Icon(icon, size: 40, color: AppColors.textSecondary),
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

class _ProductGrid extends StatelessWidget {
  const _ProductGrid({
    required this.products,
    this.quantities = const {},
    this.onChangeQuantity,
  });

  final List<CustomerStorefrontProduct> products;
  final Map<String, int> quantities;
  final void Function(CustomerStorefrontProduct, int)? onChangeQuantity;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final columns = constraints.maxWidth >= 900
            ? 4
            : constraints.maxWidth >= 560
                ? 3
                : 2;
        return GridView.builder(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          itemCount: products.length,
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: columns,
            crossAxisSpacing: 12,
            mainAxisSpacing: 12,
            childAspectRatio: columns == 2 ? 0.42 : 0.68,
          ),
          itemBuilder: (context, index) => _ProductCard(
            product: products[index],
            quantity: quantities[products[index].productId] ?? 0,
            onChangeQuantity: onChangeQuantity,
          ),
        );
      },
    );
  }
}

class _ProductCard extends StatelessWidget {
  const _ProductCard({
    required this.product,
    required this.quantity,
    required this.onChangeQuantity,
  });

  final CustomerStorefrontProduct product;
  final int quantity;
  final void Function(CustomerStorefrontProduct, int)? onChangeQuantity;

  @override
  Widget build(BuildContext context) {
    final name = product.name.trim();
    final price = _hasValidProductPrice(product)
        ? _formatStorefrontPrice(product.priceValue!)
        : 'Preço indisponível';
    final stock = product.stockQuantity;
    final validStock =
        stock != null && stock.isFinite && stock.toInt() == stock && stock >= 0;
    final availability = product.isAvailable == false
        ? 'Indisponível'
        : validStock && stock == 0
            ? 'Sem estoque'
            : stock != null && !validStock
                ? 'Estoque indisponível'
                : product.isAvailable == true
                    ? 'Disponível'
                    : product.availabilityLabel?.trim() ??
                        'Disponibilidade não informada';
    final description = product.description?.trim();
    final delivery = product.deliveryInformation?.trim();
    return Card(
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: _StoreImage(
              imageUrl: product.imageUrl,
              icon: Icons.image_outlined,
              label: 'Foto não disponível',
              borderRadius: BorderRadius.zero,
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  name.isEmpty ? 'Nome não informado' : name,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.titleSmall,
                ),
                const SizedBox(height: 6),
                Text(
                  price,
                  style: Theme.of(context).textTheme.bodyMedium,
                ),
                const SizedBox(height: 4),
                Text(
                  availability,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                if (validStock) ...[
                  const SizedBox(height: 4),
                  Text(
                    'Estoque: ${stock.toInt()}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ] else ...[
                  const SizedBox(height: 4),
                  Text(
                    stock == null
                        ? 'Estoque não informado'
                        : 'Estoque inválido',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
                if (description != null && description.isNotEmpty) ...[
                  const SizedBox(height: 6),
                  Text(
                    description,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ],
                if (delivery != null && delivery.isNotEmpty) ...[
                  const SizedBox(height: 6),
                  Text(
                    delivery,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ],
                if (onChangeQuantity != null && product.productId != null) ...[
                  const SizedBox(height: 8),
                  if (quantity == 0)
                    SizedBox(
                      width: double.infinity,
                      child: OutlinedButton.icon(
                        onPressed: _canAddProductToCart(product)
                            ? () => onChangeQuantity!(product, 1)
                            : null,
                        icon: const Icon(Icons.add_shopping_cart_outlined),
                        label: const Text('Adicionar'),
                      ),
                    )
                  else
                    Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        IconButton(
                          tooltip: 'Diminuir quantidade',
                          onPressed: () => onChangeQuantity!(product, -1),
                          icon: const Icon(Icons.remove_circle_outline),
                        ),
                        Text('$quantity'),
                        IconButton(
                          tooltip: 'Aumentar quantidade',
                          onPressed: _canAddProductToCart(product) &&
                                  quantity < product.stockQuantity!
                              ? () => onChangeQuantity!(product, 1)
                              : null,
                          icon: const Icon(Icons.add_circle_outline),
                        ),
                      ],
                    ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _OrderSummary extends StatelessWidget {
  const _OrderSummary({
    super.key,
    required this.products,
    required this.quantities,
    required this.total,
    required this.onRemove,
    required this.currentProductIds,
  });

  final List<CustomerStorefrontProduct> products;
  final Map<String, int> quantities;
  final num? total;
  final ValueChanged<String> onRemove;
  final Set<String> currentProductIds;

  @override
  Widget build(BuildContext context) => Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('Resumo do pedido',
                  style: Theme.of(context).textTheme.titleMedium),
              const SizedBox(height: 4),
              Text(
                'Valores informativos da vitrine; o serviço valida preço e estoque ao registrar.',
                style: Theme.of(context).textTheme.bodySmall,
              ),
              const SizedBox(height: 12),
              for (final product in products)
                if (product.productId != null &&
                    (quantities[product.productId] ?? 0) > 0)
                  _CartProductRow(
                    product: product,
                    quantity: quantities[product.productId]!,
                    isCurrent: currentProductIds.contains(product.productId),
                    onRemove: () => onRemove(product.productId!),
                  ),
              const Divider(),
              Text(
                total == null
                    ? 'Total indisponível: revise produtos, disponibilidade e estoque.'
                    : 'Total: ${_formatStorefrontPrice(total!)}',
                style: Theme.of(context).textTheme.titleMedium,
              ),
            ],
          ),
        ),
      );
}

class _CartProductRow extends StatelessWidget {
  const _CartProductRow({
    required this.product,
    required this.quantity,
    required this.isCurrent,
    required this.onRemove,
  });

  final CustomerStorefrontProduct product;
  final int quantity;
  final bool isCurrent;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final price = product.priceValue;
    final hasValidPrice = _hasValidProductPrice(product);
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Row(
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: _StoreImage(
              imageUrl: product.imageUrl,
              icon: Icons.image_outlined,
              label: 'Foto não disponível',
              width: 56,
              height: 56,
              borderRadius: BorderRadius.zero,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  product.name.isEmpty ? 'Nome não informado' : product.name,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.titleSmall,
                ),
                Text(
                  '$quantity × ${hasValidPrice ? _formatStorefrontPrice(price!) : 'Preço indisponível'}',
                ),
                Text(
                  !hasValidPrice
                      ? 'Subtotal indisponível'
                      : 'Subtotal: ${_formatStorefrontPrice(price! * quantity)}',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                if (!isCurrent || product.isAvailable != true)
                  const Text('Produto indisponível na vitrine atual.'),
                if (product.stockQuantity != null &&
                    quantity > product.stockQuantity!)
                  const Text('Quantidade acima do estoque atual.'),
              ],
            ),
          ),
          IconButton(
            onPressed: onRemove,
            tooltip: 'Remover do carrinho',
            icon: const Icon(Icons.delete_outline),
          ),
        ],
      ),
    );
  }
}

class _OrderError extends StatelessWidget {
  const _OrderError({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          border: Border.all(color: Theme.of(context).colorScheme.error),
          borderRadius: BorderRadius.circular(8),
        ),
        child: Text(message,
            style: TextStyle(color: Theme.of(context).colorScheme.error)),
      );
}

class _StoreImage extends StatelessWidget {
  const _StoreImage({
    required this.imageUrl,
    required this.icon,
    required this.label,
    required this.borderRadius,
    this.height,
    this.width,
  });

  final String? imageUrl;
  final IconData icon;
  final String label;
  final double? height;
  final double? width;
  final BorderRadius borderRadius;

  @override
  Widget build(BuildContext context) {
    final url = imageUrl?.trim();
    final hasImage = url != null && url.isNotEmpty;
    return Container(
      height: height,
      width: width,
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: borderRadius,
        border: Border.all(color: AppColors.divider),
      ),
      clipBehavior: Clip.antiAlias,
      child: hasImage
          ? Image.network(
              url,
              fit: BoxFit.cover,
              loadingBuilder: (context, child, loadingProgress) {
                if (loadingProgress == null) return child;

                final expectedBytes = loadingProgress.expectedTotalBytes;
                final progress = expectedBytes == null || expectedBytes <= 0
                    ? null
                    : loadingProgress.cumulativeBytesLoaded / expectedBytes;
                return Center(
                  child: SizedBox(
                    width: 24,
                    height: 24,
                    child: CircularProgressIndicator(
                      value: progress,
                      strokeWidth: 2,
                    ),
                  ),
                );
              },
              errorBuilder: (context, error, stackTrace) =>
                  _ImageFallback(icon: icon, label: label),
            )
          : _ImageFallback(icon: icon, label: label),
    );
  }
}

class _ImageFallback extends StatelessWidget {
  const _ImageFallback({required this.icon, required this.label});

  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Icon(icon, size: 32, color: AppColors.textSecondary),
        const SizedBox(height: 8),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: Text(
            label,
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.bodyMedium,
          ),
        ),
      ],
    );
  }
}
