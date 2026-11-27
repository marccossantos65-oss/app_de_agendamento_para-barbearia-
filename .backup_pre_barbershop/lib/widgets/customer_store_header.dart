import 'package:flutter/material.dart';

import '../core/theme/app_colors.dart';

/// Cabeçalho da loja na vitrine pública com logo, nome e ações rápidas.
class CustomerStoreHeader extends StatelessWidget {
  const CustomerStoreHeader({
    super.key,
    required this.companyName,
    required this.description,
    required this.logoUrl,
    required this.coverUrl,
    required this.whatsapp,
    required this.address,
    required this.city,
    required this.deliveryInformation,
    required this.onOpenWhatsApp,
    required this.onViewStoreInfo,
  });

  final String? companyName;
  final String? description;
  final String? logoUrl;
  final String? coverUrl;
  final String? whatsapp;
  final String? address;
  final String? city;
  final String? deliveryInformation;
  final VoidCallback onOpenWhatsApp;
  final VoidCallback onViewStoreInfo;

  @override
  Widget build(BuildContext context) {
    return Container();
  }
}