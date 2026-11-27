import 'package:flutter/material.dart';

import '../core/theme/app_colors.dart';
import '../services/storefront_resolver.dart';

/// Tela de detalhes de um produto da vitrine.
class CustomerProductDetailScreen extends StatefulWidget {
  const CustomerProductDetailScreen({
    super.key,
    required this.storeCode,
    required this.productId,
  });

  final String storeCode;
  final String productId;

  @override
  State<CustomerProductDetailScreen> createState() =>
      _CustomerProductDetailScreenState();
}

class _CustomerProductDetailScreenState
    extends State<CustomerProductDetailScreen> {
  @override
  Widget build(BuildContext context) {
    return Container();
  }
}