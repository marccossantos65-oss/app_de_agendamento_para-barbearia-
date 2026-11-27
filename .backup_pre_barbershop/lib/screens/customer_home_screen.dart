import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../core/local_dev_mode.dart';
import '../core/theme/app_colors.dart';
import '../services/storefront_resolver.dart';
import '../widgets/customer_nav_bar.dart';
import '../widgets/customer_product_card.dart';
import '../widgets/customer_store_header.dart';
import 'customer_product_detail_screen.dart';
import 'customer_store_entry_screen.dart';

/// Tela inicial da vitrine pública. Sem login obrigatório.
class CustomerHomeScreen extends StatefulWidget {
  const CustomerHomeScreen({super.key});

  @override
  State<CustomerHomeScreen> createState() => _CustomerHomeScreenState();
}

class _CustomerHomeScreenState extends State<CustomerHomeScreen> {
  @override
  Widget build(BuildContext context) {
    return _buildBody(context);
  }

  Widget _buildBody(BuildContext context) {
    if (_isLoading && _storeCode == null) {
      return const Scaffold(
        body: Center(child: CircularProgressIndicator()),
      );
    }

    if (!_storeResolved && _storeCode == null) {
      return _buildStoreEntry(context);
    }

    if (_error != null) {
      return Scaffold(
        appBar: AppBar(title: const Text('Vitrine')),
        body: Center(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const Icon(Icons.error_outline, size: 64, color: AppColors.textSecondary),
              const SizedBox(height: 16),
              Text(_error!, style: Theme.of(context).textTheme.bodyLarge),
              const SizedBox(height: 24),
              ElevatedButton.icon(
                onPressed: _openStoreEntry,
                icon: const Icon(Icons.storefront_outlined),
                label: const Text('Informe o código da loja'),
              ),
            ],
          ),
        ),
      );
    }

    return Scaffold(
      appBar: AppBar(
        title: _storeData != null
            ? Text(_storeData!['companyName'] ?? 'Vitrine')
            : const Text('Vitrine'),
        actions: [
          IconButton(
            icon: const Icon(Icons.chat_outlined),
            onPressed: _openWhatsApp,
            tooltip: 'Contato WhatsApp',
          ),
          IconButton(
            icon: Badge(
              label: Text('$_cartItemCount'),
              child: const Icon(Icons.shopping_cart_outlined),
            ),
            onPressed: _quantities.isEmpty ? null : () {},
            tooltip: 'Carrinho',
          ),
        ],
      ),
      body: Column(
        children: [
          if (_storeData != null)
            CustomerStoreHeader(
              companyName: _storeData!['companyName'],
              description: _storeData!['description'],
              logoUrl: _storeData!['logoUrl'],
              coverUrl: _storeData!['coverUrl'],
              whatsapp: _storeData!['whatsapp'],
              address: _storeData!['address'],
              city: _storeData!['city'],
              deliveryInformation: _storeData!['deliveryInformation'],
              onOpenWhatsApp: _openWhatsApp,
              onViewStoreInfo: () {},
            ),
          const SizedBox(height: 8),
          _buildSearchBar(context),
          const SizedBox(height: 8),
          _buildFilterChips(context),
          const SizedBox(height: 8),
          Expanded(
            child: _buildProductGrid(context),
          ),
        ],
      ),
      bottomNavigationBar: CustomerNavBar(
        currentIndex: _selectedTab,
        onTap: (index) => setState(() => _selectedTab = index),
        cartCount: _cartItemCount,
      ),
    );
  }

  Widget _buildStoreEntry(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Vitrine Pública')),
      body: const Center(
        child: CustomerStoreCodeEntryWidget(),
      ),
    );
  }

  Widget _buildSearchBar(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12),
      child: TextField(
        decoration: InputDecoration(
          hintText: 'Pesquisar produtos',
          prefixIcon: const Icon(Icons.search),
          suffixIcon: _searchText.isEmpty
              ? null
              : IconButton(
                  icon: const Icon(Icons.close),
                  onPressed: () => setState(() => _searchText = ''),
                ),
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(8),
            borderSide: const BorderSide(color: AppColors.divider),
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(8),
            borderSide: const BorderSide(color: AppColors.divider),
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(8),
            borderSide: const BorderSide(color: AppColors.accent),
          ),
          filled: true,
          fillColor: AppColors.surface,
        ),
        onChanged: (value) => setState(() => _searchText = value),
      ),
    );
  }

  Widget _buildFilterChips(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12),
      child: Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          FilterChip(
            label: const Text('Disponíveis'),
            selected: _availableOnly,
            onSelected: (selected) => setState(() => _availableOnly = selected),
          ),
          FilterChip(
            label: const Text('Com estoque'),
            selected: _inStockOnly,
            onSelected: (selected) => setState(() => _inStockOnly = selected),
          ),
        ],
      ),
    );
  }

  Widget _buildProductGrid(BuildContext context) {
    final visible = _visibleProducts;
    if (visible.isEmpty) {
      return const Center(
        child: _ProductMessage(
          icon: Icons.search_off_outlined,
          message: 'Nenhum produto corresponde aos filtros.',
        ),
      );
    }
    return GridView.builder(
      padding: const EdgeInsets.all(12),
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 2,
        crossAxisSpacing: 12,
        mainAxisSpacing: 12,
        childAspectRatio: 0.78,
      ),
      itemCount: visible.length,
      itemBuilder: (context, index) {
        final product = visible[index];
        final productId = product['productId'] ?? '';
        return CustomerProductCard(
          product: product,
          quantity: _quantities[productId] ?? 0,
          onChangeQuantity: (delta) => _changeQuantity(productId, delta),
          onTap: () => _openProductDetail(product),
        );
      },
    );
  }

  List<Map<String, dynamic>> get _visibleProducts {
    final normalized = _searchText.trim().toLowerCase();
    return _products.where((product) {
      if (_availableOnly &&
          (product['isAvailable'] is! bool || product['isAvailable'] != true)) {
        return false;
      }
      if (_inStockOnly) {
        final stock = product['stockQuantity'];
        if (stock is! num || !stock.isFinite || stock <= 0) {
          return false;
        }
      }
      if (normalized.isNotEmpty) {
        final name = product['name'] is String ? product['name'] as String : '';
        if (!name.toLowerCase().contains(normalized)) return false;
      }
      return true;
    }).toList();
  }

  String? _storeCode;
  bool _storeResolved = false;
  Map<String, dynamic>? _storeData;
  List<Map<String, dynamic>> _products = [];
  final Map<String, int> _quantities = {};
  final Set<String> _favorites = {};
  String _searchText = '';
  bool _availableOnly = false;
  bool _inStockOnly = false;
  bool _isLoading = true;
  String? _error;
  int _selectedTab = 0;

  @override
  void initState() {
    super.initState();
    _checkStoreCode();
  }

  Future<void> _checkStoreCode() async {
    setState(() {
      _isLoading = true;
      _error = null;
    });

    if (LocalDevConfig.enabled) {
      setState(() {
        _storeCode = LocalDevConfig.devStoreCode;
        _storeResolved = true;
        _isLoading = false;
      });
      _loadStoreAndProducts();
      return;
    }

    setState(() {
      _isLoading = false;
    });
  }


  Future<void> _loadStoreAndProducts() async {
    if (_storeCode == null) return;
    setState(() {
      _isLoading = true;
      _error = null;
    });

    try {
      final resolver = StorefrontResolver();
      final storeRef = await resolver.resolve(_storeCode!);
      if (storeRef == null) {
        setState(() {
          _error = 'Código de loja inválido ou não encontrado.';
          _isLoading = false;
        });
        return;
      }

      setState(() {
        _storeData = {
          'companyName': storeRef.companyName,
          'description': storeRef.description,
          'logoUrl': storeRef.logoUrl,
          'coverUrl': storeRef.coverUrl,
          'whatsapp': storeRef.whatsapp,
          'address': storeRef.address,
          'city': storeRef.city,
          'deliveryInformation': storeRef.deliveryInformation,
        };
        _storeResolved = true;
      });

      _loadProducts(_storeCode!);
    } catch (e) {
      setState(() {
        _error = 'Não foi possível carregar a loja. Tente novamente.';
        _isLoading = false;
      });
    }
  }


  Future<void> _loadProducts(String code) async {
    try {
      final snapshot = await FirebaseFirestore.instance
          .collection('publicStores')
          .doc(code)
          .collection('products')
          .get();

      final products = snapshot.docs.map((doc) {
        final data = doc.data();
        return {
          ...data,
          'productId': doc.id,
        };
      }).toList();

      setState(() {
        _products = products;
        _isLoading = false;
      });
    } catch (e) {
      setState(() {
        _error = 'Não foi possível carregar os produtos.';
        _isLoading = false;
      });
    }
  }


  int get _cartItemCount =>
      _quantities.values.fold<int>(0, (total, q) => total + q);

  num get _cartTotal {
    num total = 0;
    for (final entry in _quantities.entries) {
      final product = _products.firstWhere(
        (p) => p['productId'] == entry.key,
        orElse: () => <String, dynamic>{},
      );
      final price = product['price'];
      if (price is num) total += price * entry.value;
    }
    return total;
  }

  void _changeQuantity(String productId, int delta) {
    final next = (_quantities[productId] ?? 0) + delta;
    if (next < 0) return;

    final product = _products.firstWhere(
      (p) => p['productId'] == productId,
      orElse: () => <String, dynamic>{},
    );

    if (delta > 0) {
      final isAvailable = product['isAvailable'] is bool &&
          product['isAvailable'] == true;
      final stock = product['stockQuantity'];
      final price = product['price'];
      if (!isAvailable ||
          stock is! num ||
          !stock.isFinite ||
          stock <= 0 ||
          price is! num ||
          !price.isFinite ||
          price <= 0 ||
          next > stock.toInt()) {
        setState(() => _error = 'Quantidade excede o estoque disponível.');
        return;
      }
    }

    setState(() {
      _error = null;
      if (next == 0) {
        _quantities.remove(productId);
      } else {
        _quantities[productId] = next;
      }
    });
  }


  void _toggleFavorite(String productId) {
    setState(() {
      if (_favorites.contains(productId)) {
        _favorites.remove(productId);
      } else {
        _favorites.add(productId);
      }
    });
  }

  bool _isFavorite(String productId) => _favorites.contains(productId);

  void _openStoreEntry() async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => const CustomerStoreEntryScreen(),
      ),
    );
  }

  void _openProductDetail(Map<String, dynamic> product) {
    final productId = product['productId'];
    if (productId == null || productId is! String) return;
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => CustomerProductDetailScreen(
          storeCode: _storeCode!,
          productId: productId,
        ),
      ),
    );
  }

  String _formatPrice(num value) {
    final parts = value.toStringAsFixed(2).split('.');
    final whole = parts[0].replaceAllMapped(
      RegExp(r'\B(?=(\d{3})+(?!\d))'),
      (_) => '.',
    );
    return 'R\$ $whole,${parts[1]}';
  }

  Future<void> _openWhatsApp() async {
    final whatsapp = _storeData?['whatsapp'];
    if (whatsapp == null || whatsapp.trim().isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('WhatsApp da loja não configurado.')),
      );
      return;
    }
    final digits = whatsapp.replaceAll(RegExp(r'\D'), '');
    final uri = Uri.https('wa.me', '/$digits');
    final launched = await launchUrl(uri, mode: LaunchMode.externalApplication);
    if (!launched && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Não foi possível abrir o WhatsApp.')),
      );
    }
  }
}

class _ProductMessage extends StatelessWidget {
  const _ProductMessage({required this.icon, required this.message});

  final IconData icon;
  final String message;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Icon(icon, size: 64, color: AppColors.textSecondary),
        const SizedBox(height: 16),
        Text(
          message,
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                color: AppColors.textSecondary,
              ),
        ),
      ],
    );
  }
}

