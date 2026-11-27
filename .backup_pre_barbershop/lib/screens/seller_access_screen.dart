import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

import '../core/local_dev_mode.dart';
import '../core/theme/app_colors.dart';
import '../models/store_access.dart';
import 'seller_dashboard_screen.dart';

/// Tela para solicitação, validação de identidade e ativação segura do acesso
/// do lojista proprietário, cumprindo os 7 passos do fluxo comercial.
class SellerAccessScreen extends StatefulWidget {
  const SellerAccessScreen({super.key});

  @override
  State<SellerAccessScreen> createState() => _SellerAccessScreenState();
}

class _SellerAccessScreenState extends State<SellerAccessScreen> {
  final _activationCodeController = TextEditingController();
  bool _loading = false;
  String? _errorMessage;
  String? _successMessage;

  @override
  void dispose() {
    _activationCodeController.dispose();
    super.dispose();
  }

  Future<void> _requestOwnerAccess() async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) {
      setState(() => _errorMessage = 'Entre na sua conta para solicitar acesso.');
      return;
    }

    setState(() {
      _loading = true;
      _errorMessage = null;
      _successMessage = null;
    });

    try {
      final activationCode = _activationCodeController.text.trim();
      final functions = FirebaseFunctions.instanceFor(region: 'southamerica-east1');
      final result = await functions
          .httpsCallable('requestStoreOwnerAccess')
          .call<Map<String, dynamic>>({
        if (activationCode.isNotEmpty) 'activationCode': activationCode,
      });

      final data = result.data;

      // Passo 6: Atualiza os Custom Claims na sessão local
      await user.getIdTokenResult(true);

      // Carrega o modelo de permissões atualizado
      final access = await StoreAccess.forUser(user);

      if (!mounted) return;

      setState(() {
        _loading = false;
        _successMessage = data['message']?.toString() ??
            'Acesso de lojista ativado com sucesso!';
      });

      // Passo 7: Redireciona ao painel do lojista
      await Future<void>.delayed(const Duration(milliseconds: 600));
      if (!mounted) return;

      Navigator.of(context).pushReplacement(
        MaterialPageRoute<void>(
          builder: (_) => SellerDashboardScreen(
            access: access,
            onLogout: () => FirebaseAuth.instance.signOut(),
          ),
        ),
      );
    } on FirebaseFunctionsException catch (e) {
      // Bloqueio: Cloud Functions exigem plano Blaze e não estão implantadas.
      // Em modo de desenvolvimento local, simulamos a ativação para permitir
      // testes do painel do lojista sem custos. Em produção, este caminho não
      // é executado (as Functions devem estar implantadas e ativas).
      if (LocalDevConfig.enabled &&
          (e.code == 'unavailable' || e.code == 'not-found')) {
        await _simulateOwnerAccess(user);
        return;
      }

      if (!mounted) return;
      setState(() {
        _loading = false;
        _errorMessage = switch (e.code) {
          'unauthenticated' => 'Faça login antes de ativar o acesso.',
          'permission-denied' =>
            e.message ?? 'Código de ativação inválido ou instalação já possui proprietário.',
          'failed-precondition' =>
            e.message ?? 'Não foi possível autorizar o acesso da conta.',
          'resource-exhausted' =>
            'Limite momentâneo atingido. Tente novamente em instantes.',
          _ => 'Erro na ativação (${e.code}): ${e.message ?? 'Tente novamente.'}',
        };
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _errorMessage = 'Falha ao solicitar autorização de lojista: $e';
      });
    }
  }

  /// Simula a ativação de proprietário em modo de desenvolvimento local.
  ///
  /// Cria um objeto `StoreAccess` com role de owner e redireciona ao dashboard,
  /// sem depender de Cloud Functions nem de Custom Claims reais.
  Future<void> _simulateOwnerAccess(User user) async {
    if (!mounted) return;

    // Não expõe credenciais nem chaves privadas. Apenas simula o estado local.
    // Usa fromClaims com claims de proprietário, acessível via API pública.
    final access = StoreAccess.fromClaims(<String, dynamic>{
      'owner': true,
      'seller': true,
      'storeCode': LocalDevConfig.devStoreCode,
      'permissions': StorePermission.values.map((p) => p.name).toList(),
    });

    setState(() {
      _loading = false;
      _successMessage =
          'Modo de desenvolvimento: acesso de lojista simulado localmente. '
          'As Cloud Functions ainda não estão implantadas.';
    });

    await Future<void>.delayed(const Duration(milliseconds: 600));
    if (!mounted) return;

    Navigator.of(context).pushReplacement(
      MaterialPageRoute<void>(
        builder: (_) => SellerDashboardScreen(
          access: access,
          onLogout: () => FirebaseAuth.instance.signOut(),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Acesso do lojista'),
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 520),
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(24),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Icon(
                    Icons.admin_panel_settings_outlined,
                    size: 64,
                    color: AppColors.textPrimary,
                  ),
                  const SizedBox(height: 16),
                  Text(
                    'Ativação comercial',
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.displayMedium,
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Conecte sua conta como proprietário desta instalação comercial para gerenciar catálogo, perfil, pedidos e equipe.',
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                          color: AppColors.textSecondary,
                        ),
                  ),
                  const SizedBox(height: 24),
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Chave de ativação (opcional)',
                            style: Theme.of(context).textTheme.titleSmall,
                          ),
                          const SizedBox(height: 8),
                          TextField(
                            controller: _activationCodeController,
                            textCapitalization: TextCapitalization.characters,
                            decoration: const InputDecoration(
                              labelText: 'Código de ativação',
                              hintText: 'Deixe em branco se for o primeiro lojista',
                              border: OutlineInputBorder(),
                              prefixIcon: Icon(Icons.vpn_key_outlined),
                            ),
                          ),
                          const SizedBox(height: 8),
                          Text(
                            'Se esta instalação comercial exigir uma licença ou já tiver um proprietário cadastrado, informe o código fornecido pelo suporte.',
                            style: Theme.of(context).textTheme.bodySmall?.copyWith(
                                  color: AppColors.textSecondary,
                                ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  if (_errorMessage != null) ...[
                    const SizedBox(height: 16),
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: Colors.red.withOpacity(0.15),
                        border: Border.all(color: Colors.red.shade400),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Row(
                        children: [
                          const Icon(Icons.error_outline, color: Colors.red),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              _errorMessage!,
                              style: const TextStyle(color: Colors.red),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                  if (_successMessage != null) ...[
                    const SizedBox(height: 16),
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: Colors.green.withOpacity(0.15),
                        border: Border.all(color: Colors.green.shade400),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Row(
                        children: [
                          const Icon(Icons.check_circle_outline, color: Colors.green),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              _successMessage!,
                              style: const TextStyle(color: Colors.green),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                  const SizedBox(height: 24),
                  ElevatedButton.icon(
                    onPressed: _loading ? null : _requestOwnerAccess,
                    icon: _loading
                        ? const SizedBox(
                            width: 20,
                            height: 20,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.verified_user_outlined),
                    label: Text(
                      _loading
                          ? 'Validando autorização…'
                          : 'Ativar acesso do lojista',
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

