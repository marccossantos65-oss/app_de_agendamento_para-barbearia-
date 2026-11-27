import 'package:flutter/material.dart';

import 'customer_orders_screen.dart';
import 'customer_storefront_screen.dart';
import 'seller_access_screen.dart';

/// Public entry point for customers to open a storefront by its public code.
class CustomerStoreEntryScreen extends StatelessWidget {
  const CustomerStoreEntryScreen({super.key});

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Vitrine pública')),
        body: const SafeArea(
          child: CustomerStoreCodeEntry(showOrderHistory: false),
        ),
      );
}

/// Shared code entry used by both signed-in and signed-out customers.
class CustomerStoreCodeEntry extends StatefulWidget {
  const CustomerStoreCodeEntry({
    super.key,
    required this.showOrderHistory,
  });

  final bool showOrderHistory;

  @override
  State<CustomerStoreCodeEntry> createState() => _CustomerStoreCodeEntryState();
}

class _CustomerStoreCodeEntryState extends State<CustomerStoreCodeEntry> {
  final _storeCodeController = TextEditingController();
  String? _storeCodeError;

  static final _storeCodePattern = RegExp(r'^[A-Z0-9]{8}$');

  @override
  void dispose() {
    _storeCodeController.dispose();
    super.dispose();
  }

  void _openStore() {
    final code = _storeCodeController.text.trim().toUpperCase();
    if (!_storeCodePattern.hasMatch(code)) {
      setState(() {
        _storeCodeError = 'Informe um código com 8 letras ou números.';
      });
      return;
    }

    if (_storeCodeError != null) {
      setState(() => _storeCodeError = null);
    }
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => CustomerStorefrontScreen(storeCode: code),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 520),
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Icon(Icons.storefront_outlined, size: 56),
                const SizedBox(height: 16),
                Text(
                  'Acesse uma loja',
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.displayMedium,
                ),
                const SizedBox(height: 16),
                TextField(
                  controller: _storeCodeController,
                  textCapitalization: TextCapitalization.characters,
                  decoration: InputDecoration(
                    labelText: 'Código da loja',
                    helperText: 'Informe o código público de 8 caracteres.',
                    errorText: _storeCodeError,
                    border: const OutlineInputBorder(),
                  ),
                  onChanged: (value) {
                    if (_storeCodeError == null) return;
                    final code = value.trim().toUpperCase();
                    if (code.isEmpty || _storeCodePattern.hasMatch(code)) {
                      setState(() => _storeCodeError = null);
                    }
                  },
                  onSubmitted: (_) => _openStore(),
                ),
                const SizedBox(height: 12),
                ElevatedButton.icon(
                  onPressed: _openStore,
                  icon: const Icon(Icons.arrow_forward),
                  label: const Text('Abrir vitrine'),
                ),
                if (widget.showOrderHistory) ...[
                  const SizedBox(height: 12),
                  OutlinedButton.icon(
                    onPressed: () => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => const CustomerOrdersScreen(),
                      ),
                    ),
                    icon: const Icon(Icons.receipt_long_outlined),
                    label: const Text('Meus pedidos'),
                  ),
                  const SizedBox(height: 12),
                  TextButton.icon(
                    onPressed: () => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => const SellerAccessScreen(),
                      ),
                    ),
                    icon: const Icon(Icons.storefront_outlined),
                    label: const Text('Sou o lojista / Ativar loja'),
                  ),
                ],
              ],
            ),
          ),
        ),
      );
}
