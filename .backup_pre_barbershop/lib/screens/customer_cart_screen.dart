import 'package:flutter/material.dart';

import '../core/theme/app_colors.dart';
import '../services/storefront_resolver.dart';

/// Tela do carrinho de compras do cliente.
class CustomerCartScreen extends StatefulWidget {
  const CustomerCartScreen({super.key});

  @override
  State<CustomerCartScreen> createState() => _CustomerCartScreenState();
}

class _CustomerCartScreenState extends State<CustomerCartScreen> {
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Carrinho')),
      body: const Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.shopping_cart_outlined, size: 64, color: AppColors.textSecondary),
            SizedBox(height: 16),
            Text('Carrinho vazio'),
          ],
        ),
      ),
    );
  }
}