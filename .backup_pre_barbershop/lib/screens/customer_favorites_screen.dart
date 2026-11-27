import 'package:flutter/material.dart';

import '../core/theme/app_colors.dart';

/// Tela de favoritos do cliente.
class CustomerFavoritesScreen extends StatelessWidget {
  const CustomerFavoritesScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Favoritos')),
      body: const Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.favorite_outline, size: 64, color: AppColors.textSecondary),
            SizedBox(height: 16),
            Text('Nenhum favorito ainda'),
          ],
        ),
      ),
    );
  }
}