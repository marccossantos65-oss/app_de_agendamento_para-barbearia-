import 'package:flutter/material.dart';

import '../core/theme/app_colors.dart';
import '../services/storefront_resolver.dart;

/// Tela de checkout/finalização do pedido (sem login obrigatório).
class CustomerCheckoutScreen extends StatefulWidget {
  const CustomerCheckoutScreen({super.key});

  @override
  State<CustomerCheckoutScreen> createState() => _CustomerCheckoutScreenState();
}

class _CustomerCheckoutScreenState extends State<CustomerCheckoutScreen> {
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Finalizar pedido')),
      body: const Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.receipt_long_outlined, size: 64, color: AppColors.textSecondary),
            SizedBox(height: 16),
            Text('Checkout'),
          ],
        ),
      ),
    );
  }
}