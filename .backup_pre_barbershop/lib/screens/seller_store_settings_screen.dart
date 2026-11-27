import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

import '../core/app_identity.dart';
import '../models/store_access.dart';
import '../core/theme/app_colors.dart';
import 'seller_business_profile_screen.dart';

/// Read-only overview of store settings and deployment-dependent capabilities.
class SellerStoreSettingsScreen extends StatelessWidget {
  const SellerStoreSettingsScreen({super.key, required this.access});

  final StoreAccess access;

  @override
  Widget build(BuildContext context) {
    if (!access.isOwner) {
      return Scaffold(
        appBar: AppBar(title: const Text('Configurações da loja')),
        body:
            const Center(child: Text('Esta área é exclusiva do proprietário.')),
      );
    }
    final uid = FirebaseAuth.instance.currentUser?.uid;

    return Scaffold(
      appBar: AppBar(title: const Text('Configurações da loja')),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 760),
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
              children: [
                const _SectionTitle(title: 'Dados comerciais'),
                const SizedBox(height: 10),
                _BusinessProfileCard(uid: uid),
                const SizedBox(height: 12),
                _SettingsAction(
                  icon: Icons.edit_outlined,
                  label: 'Editar perfil comercial',
                  onPressed: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => SellerBusinessProfileScreen(
                        access: access,
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 24),
                const _SectionTitle(title: 'Aplicativo'),
                const SizedBox(height: 10),
                const _InfoCard(
                  icon: Icons.info_outline,
                  title: AppIdentity.appName,
                  lines: [
                    'Versão do código-base: ${AppIdentity.codebaseVersion}',
                    'A versão deve ser atualizada junto com pubspec.yaml.',
                  ],
                ),
                const SizedBox(height: 24),
                const _SectionTitle(title: 'Recursos e configuração'),
                const SizedBox(height: 10),
                const _InfoCard(
                  icon: Icons.storefront_outlined,
                  title: 'Código público da loja',
                  lines: [
                    'Consulte o perfil comercial para solicitar ou carregar o código pela função segura. A disponibilidade depende da implantação da Cloud Function e da autorização emitida para o lojista.',
                  ],
                ),
                const SizedBox(height: 10),
                _SettingsAction(
                  icon: Icons.qr_code_2_outlined,
                  label: 'Abrir perfil e código da loja',
                  onPressed: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => SellerBusinessProfileScreen(
                        access: access,
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                const _InfoCard(
                  icon: Icons.public_outlined,
                  title: 'Vitrine para clientes',
                  lines: [
                    'O acesso público depende das Cloud Functions implantadas e de regras do Firestore que liberem somente a projeção pública allowlistada. Esse acesso não é habilitado por esta tela.',
                  ],
                ),
                const SizedBox(height: 10),
                const _InfoCard(
                  icon: Icons.image_outlined,
                  title: 'Logo, capa e imagens',
                  lines: [
                    'O aplicativo contém integração com Firebase Storage. O funcionamento depende do bucket e das regras de Storage configurados para este projeto.',
                  ],
                ),
                const SizedBox(height: 10),
                const _InfoCard(
                  icon: Icons.devices_outlined,
                  title: 'Nome e ícone instalados',
                  lines: [
                    'A identidade do código é centralizada. Nome e ícone nativos ainda precisam ser configurados nos arquivos de build de cada plataforma para cada versão da empresa.',
                    'As opções Firebase deste projeto estão configuradas para web. Cada cópia precisa receber as opções do seu projeto Firebase; outras plataformas também exigem configuração própria antes da execução.',
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _BusinessProfileCard extends StatelessWidget {
  const _BusinessProfileCard({required this.uid});

  final String? uid;

  @override
  Widget build(BuildContext context) {
    if (uid == null) {
      return const _InfoCard(
        icon: Icons.store_outlined,
        title: 'Perfil comercial indisponível',
        lines: ['Entre na conta do lojista para consultar estes dados.'],
      );
    }

    final profile = FirebaseFirestore.instance
        .collection('users')
        .doc(uid)
        .collection('businessProfile')
        .doc('data');

    return StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
      stream: profile.snapshots(),
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          final denied = snapshot.error is FirebaseException &&
              (snapshot.error as FirebaseException).code == 'permission-denied';
          return _InfoCard(
            icon: Icons.error_outline,
            title: 'Não foi possível consultar o perfil',
            lines: [
              denied
                  ? 'As regras do Firestore não permitem ler o perfil comercial desta conta.'
                  : 'Ocorreu um erro ao carregar os dados comerciais.',
            ],
          );
        }
        if (!snapshot.hasData) {
          return const Card(
            child: Padding(
              padding: EdgeInsets.all(20),
              child: Center(child: CircularProgressIndicator()),
            ),
          );
        }

        final document = snapshot.data!;
        final data = document.data();
        if (!document.exists || data == null) {
          return const _InfoCard(
            icon: Icons.store_outlined,
            title: 'Perfil comercial ainda não preenchido',
            lines: ['Cadastre os dados comerciais para exibi-los aqui.'],
          );
        }

        final companyName = _optionalString(data['companyName']);
        final description = _optionalString(data['description']);
        final whatsapp = _optionalString(data['whatsapp']);
        final logoUrl = _optionalString(data['logoUrl']);
        final coverUrl = _optionalString(data['coverUrl']);

        return Card(
          child: Padding(
            padding: const EdgeInsets.all(18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _ProfileValue(label: 'Loja', value: companyName),
                _ProfileValue(label: 'Descrição', value: description),
                _ProfileValue(label: 'WhatsApp', value: whatsapp),
                _ProfileValue(
                  label: 'Logo',
                  value: logoUrl == null ? null : 'Cadastrada',
                ),
                _ProfileValue(
                  label: 'Imagem de capa',
                  value: coverUrl == null ? null : 'Cadastrada',
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

String? _optionalString(Object? value) {
  if (value is! String || value.trim().isEmpty) return null;
  return value.trim();
}

class _ProfileValue extends StatelessWidget {
  const _ProfileValue({required this.label, required this.value});

  final String label;
  final String? value;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 5),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              width: 120,
              child: Text(label, style: Theme.of(context).textTheme.bodyMedium),
            ),
            Expanded(
              child: Text(
                value ?? 'Não informado',
                style: Theme.of(context).textTheme.bodyLarge,
              ),
            ),
          ],
        ),
      );
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle({required this.title});

  final String title;

  @override
  Widget build(BuildContext context) => Text(
        title,
        style: Theme.of(context).textTheme.titleLarge?.copyWith(
              color: AppColors.textPrimary,
              fontWeight: FontWeight.w600,
            ),
      );
}

class _InfoCard extends StatelessWidget {
  const _InfoCard(
      {required this.icon, required this.title, required this.lines});

  final IconData icon;
  final String title;
  final List<String> lines;

  @override
  Widget build(BuildContext context) => Card(
        child: Padding(
          padding: const EdgeInsets.all(18),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(icon, color: AppColors.textSecondary),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      title,
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                  ),
                ],
              ),
              for (final line in lines) ...[
                const SizedBox(height: 8),
                Text(line, style: Theme.of(context).textTheme.bodyMedium),
              ],
            ],
          ),
        ),
      );
}

class _SettingsAction extends StatelessWidget {
  const _SettingsAction({
    required this.icon,
    required this.label,
    required this.onPressed,
  });

  final IconData icon;
  final String label;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => Card(
        child: ListTile(
          leading: Icon(icon),
          title: Text(label),
          trailing: const Icon(Icons.arrow_forward_ios, size: 16),
          onTap: onPressed,
        ),
      );
}
