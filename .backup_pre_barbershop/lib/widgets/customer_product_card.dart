import 'package:flutter/material.dart';

import '../core/theme/app_colors.dart';

/// Card moderno de produto para a vitrine pública.
class CustomerProductCard extends StatelessWidget {
  const CustomerProductCard({
    super.key,
    required this.product,
    required this.quantity,
    required this.onChangeQuantity,
    required this.onTap,
  });

  final Map<String, dynamic> product;
  final int quantity;
  final ValueChanged<int> onChangeQuantity;
  final VoidCallback onTap;

  bool get _isAvailable =>
      product['isAvailable'] is bool && product['isAvailable'] == true;

  num? get _stockQuantity {
    final stock = product['stockQuantity'];
    return stock is num ? stock : null;
  }

  num? get _price {
    final price = product['price'];
    return price is num ? price : null;
  }

  bool get _hasValidPrice =>
      _price != null && _price!.isFinite && _price! > 0;

  bool get _canAdd =>
      _isAvailable &&
      _hasValidPrice &&
      _stockQuantity != null &&
      _stockQuantity!.isFinite &&
      _stockQuantity! > 0;

  @override
  Widget build(BuildContext context) {
    return _buildCard(context);
  }

  Widget _buildCard(BuildContext context) {
    final imageUrls = product['imageUrls'];
    final imageUrl = _primaryImageUrl(imageUrls);
    final name = product['name'] is String ? product['name'] as String : '';
    final price = _price;
    final availability = _isAvailable ? 'Disponível' : 'Indisponível';
    final stockText = _stockQuantity != null
        ? 'Estoque: ${_stockQuantity!.toInt()}'
        : 'Estoque não informado';
    final quantityInCart = quantity;

    return Card(
      color: AppColors.surface,
      margin: const EdgeInsets.only(bottom: 12),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _ProductImage(
              imageUrl: imageUrl,
              label: 'Imagem do produto não disponível',
            ),
            const SizedBox(height: 10),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    name.isEmpty ? 'Nome não informado' : name,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                  ),
                  const SizedBox(height: 6),
                  _buildPriceAndAvailability(context, price, availability),
                  const SizedBox(height: 6),
                  Text(
                    stockText,
                    style: Theme.of(context)
                        .textTheme
                        .bodySmall
                        ?.copyWith(
                          color: AppColors.textSecondary,
                        ),
                  ),
                  if (product['deliveryInformation'] is String &&
                      (product['deliveryInformation'] as String)
                          .trim()
                          .isNotEmpty)
                    ...[
                      const SizedBox(height: 6),
                      _buildDeliveryInfo(context, product),
                    ],
                  const SizedBox(height: 10),
                  _buildQuantityControls(context, quantityInCart),
                  const SizedBox(height: 12),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildPriceAndAvailability(
    BuildContext context,
    num? price,
    String availability,
  ) {
    return Row(
      children: [
        if (_hasValidPrice)
          Text(
            '${_formatStorefrontPrice(price!)}',
            style: Theme.of(context)
                .textTheme
                .bodyLarge
                ?.copyWith(
                  fontWeight: FontWeight.bold,
                  color: AppColors.accent,
                ),
          )
        else
          Text(
            'Preço indisponível',
            style: Theme.of(context)
                .textTheme
                .bodyMedium
                ?.copyWith(
                  color: AppColors.textSecondary,
                ),
          ),
        const Spacer(),
        Container(
          padding: const EdgeInsets.symmetric(
            horizontal: 8,
            vertical: 4,
          ),
          decoration: BoxDecoration(
            color: _isAvailable
                ? AppColors.primary.withOpacity(0.15)
                : AppColors.error.withOpacity(0.15),
            borderRadius: BorderRadius.circular(6),
            border: Border.all(
              color: _isAvailable
                  ? AppColors.primary.withOpacity(0.5)
                  : AppColors.error.withOpacity(0.5),
            ),
          ),
          child: Text(
            availability,
            style: TextStyle(
              color: _isAvailable
                  ? AppColors.primary
                  : AppColors.error,
              fontSize: 11,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildDeliveryInfo(BuildContext context, Map<String, dynamic> product) {
    return Row(
      children: [
        const Icon(
          Icons.local_shipping_outlined,
          size: 14,
          color: AppColors.textSecondary,
        ),
        const SizedBox(width: 6),
        Expanded(
          child: Text(
            (product['deliveryInformation'] as String).trim(),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: Theme.of(context)
                .textTheme
                .bodySmall
                ?.copyWith(
                      color: AppColors.textSecondary,
                    ),
          ),
        ),
      ],
    );
  }

  Widget _buildQuantityControls(
    BuildContext context,
    int quantityInCart,
  ) {
    return Row(
      children: [
        if (quantityInCart > 0) ...[
          IconButton(
            icon: const Icon(Icons.remove_circle_outline,
                color: AppColors.textSecondary),
            onPressed: _canAdd
                ? () => onChangeQuantity(-1)
                : null,
            tooltip: 'Diminuir quantidade',
          ),
          Text(
            '$quantityInCart',
            style: Theme.of(context)
                .textTheme
                .bodyMedium
                ?.copyWith(fontWeight: FontWeight.bold),
          ),
          IconButton(
            icon: const Icon(Icons.add_circle_outline,
                color: AppColors.accent),
            onPressed: _canAdd &&
                    quantityInCart < _stockQuantity!.toInt()
                ? () => onChangeQuantity(1)
                : null,
            tooltip: 'Aumentar quantidade',
          ),
        ] else
          Expanded(
            child: OutlinedButton.icon(
              onPressed: _canAdd
                  ? () => onChangeQuantity(1)
                  : null,
              icon: const Icon(
                  Icons.add_shopping_cart_outlined,
                  size: 18),
              label: const Text('Adicionar'),
              style: OutlinedButton.styleFrom(
                foregroundColor: _canAdd
                    ? AppColors.accent
                    : AppColors.textSecondary,
                side: BorderSide(
                  color: _canAdd
                      ? AppColors.accent
                      : AppColors.divider,
                ),
                minimumSize: Size.zero,
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 8,
                ),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
            ),
          ),
      ],
    );
  }

  String? _primaryImageUrl(Object? value) {
    if (value is! List) return null;
    for (final image in value) {
      if (image is String && image.trim().isNotEmpty) return image.trim();
    }
    return null;
  }

  String _formatStorefrontPrice(num value) {
    final parts = value.toStringAsFixed(2).split('.');
    final whole = parts[0].replaceAllMapped(
      RegExp(r'\B(?=(\d{3})+(?!\d))'),
      (_) => '.',
    );
    return 'R\$ $whole,${parts[1]}';
  }

class _ProductImage extends StatelessWidget {
  const _ProductImage({required this.imageUrl, required this.label});

  final String? imageUrl;
  final String label;

  @override
  Widget build(BuildContext context) {
    final url = imageUrl?.trim();
    final hasImage = url != null && url.isNotEmpty;
    return Container(
      height: 160,
      width: double.infinity,
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.divider),
      ),
      clipBehavior: Clip.antiAlias,
      child: hasImage
          ? Image.network(
              url!,
              fit: BoxFit.cover,
              loadingBuilder: (context, child, loadingProgress) {
                if (loadingProgress == null) return child;
                return Center(
                  child: SizedBox(
                    width: 24,
                    height: 24,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      value: loadingProgress.expectedTotalBytes == null
                          ? null
                          : loadingProgress.cumulativeBytesLoaded /
                              loadingProgress.expectedTotalBytes!,
                    ),
                  ),
                );
              },
              errorBuilder: (context, error, stackTrace) =>
                  _ImageFallback(icon: Icons.image_outlined, label: label),
            )
          : _ImageFallback(icon: Icons.image_outlined, label: label),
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
        Icon(icon, size: 40, color: AppColors.textSecondary),
        const SizedBox(height: 8),
        Text(
          label,
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                color: AppColors.textSecondary,
              ),
        ),
      ],
    );
  }
}
