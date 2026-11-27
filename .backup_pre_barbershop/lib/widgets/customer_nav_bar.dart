import 'package:flutter/material.dart';

import '../core/theme/app_colors.dart';

/// Barra de navegação inferior da vitrine do cliente.
class CustomerNavBar extends StatelessWidget {
  const CustomerNavBar({
    super.key,
    required this.currentIndex,
    required this.onTap,
    required this.cartCount,
  });

  final int currentIndex;
  final ValueChanged<int> onTap;
  final int cartCount;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: AppColors.surface,
        border: Border(
          top: BorderSide(color: AppColors.divider),
        ),
      ),
      child: SafeArea(
        child: SizedBox(
          height: 60,
          child: Row(
            children: [
              _NavItem(
                index: 0,
                label: 'Início',
                icon: Icons.home_outlined,
                activeIcon: Icons.home_filled,
                currentIndex: currentIndex,
                onTap: onTap,
              ),
              _NavItem(
                index: 1,
                label: 'Categorias',
                icon: Icons.category_outlined,
                activeIcon: Icons.category,
                currentIndex: currentIndex,
                onTap: onTap,
              ),
              _NavItem(
                index: 2,
                label: 'Favoritos',
                icon: Icons.favorite_outline,
                activeIcon: Icons.favorite,
                currentIndex: currentIndex,
                onTap: onTap,
              ),
              _NavItem(
                index: 3,
                label: 'Carrinho',
                icon: Icons.shopping_cart_outlined,
                activeIcon: Icons.shopping_cart,
                badge: cartCount > 0 ? '$cartCount' : null,
                currentIndex: currentIndex,
                onTap: onTap,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _NavItem extends StatelessWidget {
  const _NavItem({
    required this.index,
    required this.label,
    required this.icon,
    required this.activeIcon,
    required this.currentIndex,
    required this.onTap,
    this.badge,
  });

  final int index;
  final String label;
  final IconData icon;
  final IconData activeIcon;
  final int currentIndex;
  final ValueChanged<int> onTap;
  final String? badge;

  bool get _isActive => currentIndex == index;

  @override
  Widget build(BuildContext context) {
    final color = _isActive ? AppColors.accent : AppColors.textSecondary;
    return Expanded(
      child: InkWell(
        onTap: () => onTap(index),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            if (badge != null)
              Positioned(
                right: 0,
                child: Container(
                  padding: const EdgeInsets.all(4),
                  decoration: BoxDecoration(
                    color: AppColors.accent,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  constraints: const BoxConstraints(
                    minWidth: 18,
                    minHeight: 18,
                  ),
                  child: Text(
                    badge!,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 10,
                      fontWeight: FontWeight.bold,
                    ),
                    textAlign: TextAlign.center,
                  ),
                ),
              ),
            Icon(
              _isActive ? activeIcon : icon,
              size: 24,
              color: color,
            ),
            const SizedBox(height: 4),
            Text(
              label,
              style: TextStyle(
                fontSize: 12,
                color: color,
                fontWeight: _isActive ? FontWeight.w600 : FontWeight.normal,
              ),
            ),
          ],
        ),
      ),
    );
  }
}