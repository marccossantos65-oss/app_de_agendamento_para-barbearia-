import 'package:flutter/material.dart';

import '../core/theme/app_colors.dart';
import '../services/storefront_resolver.dart';

/// Tela de categorias de produtos da vitrine.
class CustomerCategoriesScreen extends StatefulWidget {
  const CustomerCategoriesScreen({super.key});

  @override
  State<CustomerCategoriesScreen> createState() =>
      _CustomerCategoriesScreenState();
}

class _CustomerCategoriesScreenState extends State<CustomerCategoriesScreen> {
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Categorias')),
      body: const Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.category_outlined, size: 64, color: AppColors.textSecondary),
            SizedBox(height: 16),
            Text('Categorias da loja'),
          ],
        ),
      ),
    );
  }
}